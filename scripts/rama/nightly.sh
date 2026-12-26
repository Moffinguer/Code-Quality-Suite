#!/usr/bin/env bash
# rama/nightly.sh - git nightly: the life cycle of the nightly line (module of git-rama.sh).
# Sourced by git-rama.sh after its option parsing; defines functions and constants only.
# why: set -euo pipefail and the variables shared between modules come from git-rama.sh
# shellcheck disable=SC2034,SC2119,SC2120,SC2164

# nightly_branches: print every branch under the nightly line, local and on origin, without its base.
# Arguments: none. Returns: 0; prints one name per line (possibly none).
nightly_branches() {
	all_branches | awk -v p="$QS_BR_NIGHTLY/" -v base="$QS_BR_NIGHTLY/$QS_BR_LEAF" 'index($0, p) == 1 && $0 != base'
}

# nightly_ots: print the OTs still on the nightly line (the second segment of its branches).
# Arguments: none. Returns: 0; prints one name per line (possibly none).
nightly_ots() { nightly_branches | cut -d/ -f2 | LC_ALL=C sort -u; }

# nightly_refs NAME: print the existing local and origin refs of the branch or folder NAME.
# Arguments: $1 branch or folder name. Returns: 0; prints full ref names (possibly none).
nightly_refs() { git for-each-ref --format='%(refname)' "refs/heads/$1" "refs/remotes/origin/$1"; }

# nightly_fetch: fetch and prune origin, refusing to go on with a view that may be stale.
# Arguments: none. Returns: 0. Errors: dies when origin exists and cannot be fetched.
nightly_fetch() {
	! has_origin || GIT_TERMINAL_PROMPT=0 git fetch -q --prune origin </dev/null ||
		die "origin cannot be fetched; nothing was changed"
}

# nightly_human QUESTION: the confirmation of a command only a human may run. It is always asked on
# the terminal; --yes does not answer it.
# Arguments: $1 the question. Returns: 0 when confirmed. Errors: dies without a terminal or on 'no'.
nightly_human() {
	local YES=0
	{ : </dev/tty; } 2>/dev/null || die "only a human runs this, from a terminal; nothing was changed"
	confirm "$1" || die "cancelled; nothing was changed"
}

# nightly_free BRANCH...: refuse when one of the branches is checked out in a worktree.
# Arguments: branch names. Returns: 0. Errors: dies naming the checked out branch.
nightly_free() {
	local b used
	used="$(git worktree list --porcelain)"
	for b in "$@"; do
		! grep -qxF "branch refs/heads/$b" <<<"$used" || die "'$b' is checked out (a worktree): switch away first"
	done
}

# nightly_state: print the line: the develop commit it was born from, its age, and each OT with its
# last commit and what is left to decide. Changes no branch.
# Arguments: none. Returns: 0.
nightly_state() {
	local base="$QS_BR_NIGHTLY/$QS_BR_LEAF" tip main ot last ots count days extra
	local -a refs=()
	fetch_origin
	tip="$(best_ref "$base" || true)"
	mapfile -t ots < <(nightly_ots)
	if [ -z "$tip" ] && [ "${#ots[@]}" -eq 0 ]; then
		say "no nightly line is open: git nightly --crear"
		return 0
	fi
	main="$(best_ref "$QS_BR_MAINLINE" || true)"
	if [ -n "$tip" ] && [ -n "$main" ]; then
		days=$((($(date +%s) - $(git log -1 --format=%ct "$tip")) / 86400))
		say "$base: born from $QS_BR_MAINLINE at $(git log -1 --format='%h (%cs' "$tip"), $days day(s) old); $QS_BR_MAINLINE is $(behind_count "$tip" "$QS_BR_MAINLINE" "$main") commit(s) ahead"
		extra="$(git rev-list --count "$main..$tip")"
		[ "$extra" = 0 ] || say "WARN: $base has $extra commit(s) that are not in $QS_BR_MAINLINE: it cannot be closed"
	else
		say "WARN: '$base' or '$QS_BR_MAINLINE' is missing"
	fi
	for ot in ${ots[@]+"${ots[@]}"}; do
		mapfile -t refs < <(nightly_refs "$QS_BR_NIGHTLY/$ot")
		count="$(git rev-list --count "${refs[@]}" --not ${tip:+"$tip"} ${main:+"$main"})"
		last="$(git for-each-ref --sort=-committerdate --count=1 \
			--format='%(committerdate:short) %(objectname:short) %(contents:subject) (%(refname:lstrip=2))' "${refs[@]}")"
		last="${last//(origin\//(}"
		printf '  %s: %s commit(s); last: %s\n' "$ot" "$count" "$last"
		printf '    to decide: git promover %s --version <v> | git nightly --descartar %s\n' "$ot" "$ot"
	done
	if [ "${#ots[@]}" -eq 0 ]; then
		say "nothing left to decide: git nightly --cerrar"
	else
		say "${#ots[@]} OT(s) to decide"
	fi
}

# nightly_create: start the line at an up-to-date develop and publish it.
# Arguments: none. Returns: 0. Errors: dies, with nothing changed, when any nightly branch exists
# locally or on origin, origin cannot be fetched, develop is missing or has unpushed commits, or
# the push is refused.
nightly_create() {
	local base="$QS_BR_NIGHTLY/$QS_BR_LEAF" main="$QS_BR_MAINLINE" from
	nightly_fetch
	! taken "$QS_BR_NIGHTLY" || die "a nightly line already exists (only one at a time): git nightly"
	from="refs/heads/$main"
	if has_origin; then
		from="refs/remotes/origin/$main"
		if exists_ref "refs/heads/$main" && exists_ref "$from"; then
			git merge-base --is-ancestor "refs/heads/$main" "$from" ||
				die "local $main has commits that are not on origin: publish them or move them away first"
		fi
	fi
	exists_ref "$from" || die "'$main' does not exist"
	git branch -q --no-track "$base" "$from"
	if has_origin && ! GIT_TERMINAL_PROMPT=0 git push -q -u origin "$base" </dev/null; then
		git branch -q -D "$base"
		die "origin refused '$base'; nothing was changed"
	fi
	say "created '$base' from $main at $(git rev-parse --short "$base")"
}

# nightly_close: delete the line once every OT is decided (human only).
# Arguments: none. Returns: 0. Errors: dies, with nothing changed, without a terminal or a yes, when
# there is no line, an OT is undecided, the base has commits that are not in develop, the base is
# checked out, or origin cannot be fetched or refuses the deletion.
nightly_close() {
	local base="$QS_BR_NIGHTLY/$QS_BR_LEAF" main ref extra ots
	nightly_fetch
	ots="$(nightly_ots | paste -sd, - | sed 's/,/, /g')"
	[ -z "$ots" ] || die "undecided OT(s): $ots. Move each into a version (git promover <ot> --version <v>) or drop it (git nightly --descartar <ot>)"
	[ -n "$(nightly_refs "$base")" ] || die "no nightly line is open"
	main="$(best_ref "$QS_BR_MAINLINE" || true)"
	[ -n "$main" ] || die "'$QS_BR_MAINLINE' does not exist"
	while IFS= read -r ref; do
		extra="$(git rev-list --count "$main..$ref")"
		[ "$extra" = 0 ] || die "${ref#refs/} has $extra commit(s) that are not in $QS_BR_MAINLINE; nothing was changed"
	done < <(nightly_refs "$base")
	nightly_free "$base"
	nightly_human "Close the nightly line and delete '$base'?"
	if exists_ref "refs/remotes/origin/$base"; then
		GIT_TERMINAL_PROMPT=0 git push -q origin ":refs/heads/$base" </dev/null ||
			die "origin refused the deletion of '$base'; nothing was changed"
	fi
	! exists_ref "refs/heads/$base" || git branch -q -D "$base"
	say "closed the nightly line; start the next one with: git nightly --crear"
}

# nightly_drop OT: drop an OT (human only): every branch under '<nightly>/OT/' is kept as
# '<archive>/<nightly>/OT/...', on origin too, in one atomic push. A branch that is never pushed
# stays local.
# Arguments: $1 the OT. Returns: 0. Errors: dies, with nothing changed, without a terminal or a
# yes, when the OT has no branches, one is checked out or diverged from origin, origin cannot be
# fetched or the push is refused.
nightly_drop() {
	local ot="${1:-}" b new tip kind i
	local -a names=() news=() tips=() refs=() leases=()
	[ -n "$ot" ] || die "usage: git nightly --descartar <ot>"
	nightly_fetch
	mapfile -t names < <(nightly_branches | awk -v p="$QS_BR_NIGHTLY/$ot" '$0 == p || index($0, p "/") == 1')
	[ "${#names[@]}" -gt 0 ] || die "no branches under '$QS_BR_NIGHTLY/$ot'"
	nightly_free "${names[@]}"
	REL_PLANNED=$'\n'
	for b in "${names[@]}"; do
		tip="$(branch_tip "$b")"
		[ "$tip" != diverged ] || die "'$b' and origin/$b have diverged: git subir or reconcile it first"
		new="$(archive_name "$b")" || die "no free archive name for '$b'"
		REL_PLANNED="$REL_PLANNED$new"$'\n'
		news+=("$new")
		tips+=("$tip")
		printf '  %-44s -> %s\n' "$b" "$new"
	done
	nightly_human "Drop '$ot' from the nightly line?"
	if has_origin; then
		for i in "${!names[@]}"; do
			b="${names[$i]}"
			kind="$(special_kind "$b")"
			if [ -z "$kind" ] || [ "$(special_prop "$kind" PUSH)" != never ]; then
				refs+=("${tips[$i]}:refs/heads/${news[$i]}")
			fi
			# why: the lease covers only the deletion, so a commit pushed meanwhile is never lost
			if exists_ref "refs/remotes/origin/$b"; then
				leases+=("--force-with-lease=refs/heads/$b:$(git rev-parse "refs/remotes/origin/$b")")
				refs+=(":refs/heads/$b")
			fi
		done
		[ "${#refs[@]}" -eq 0 ] || GIT_TERMINAL_PROMPT=0 git push -q --atomic ${leases[@]+"${leases[@]}"} origin "${refs[@]}" </dev/null ||
			die "origin refused to archive '$ot'; nothing was changed"
	fi
	for i in "${!names[@]}"; do
		git update-ref "refs/heads/${news[$i]}" "${tips[$i]}"
		! exists_ref "refs/remotes/origin/${news[$i]}" ||
			git branch -q --set-upstream-to="origin/${news[$i]}" "${news[$i]}"
		! exists_ref "refs/heads/${names[$i]}" || git branch -q -D "${names[$i]}"
	done
	say "dropped '$ot': ${#names[@]} branch(es) kept under '$QS_BR_ARCHIVE/$QS_BR_NIGHTLY/$ot'"
}

# cmd_nightly [--crear | --cerrar | --descartar OT]: state of the nightly line, or one step of its
# life cycle.
# Arguments: see above. Returns: 0. Errors: dies on an unknown argument or a refused step.
cmd_nightly() {
	case "${1:-}" in
	"") nightly_state ;;
	--crear) nightly_create ;;
	--cerrar) nightly_close ;;
	--descartar) nightly_drop "${2:-}" ;;
	*) die "usage: git nightly [--crear | --cerrar | --descartar <ot>]" ;;
	esac
}
