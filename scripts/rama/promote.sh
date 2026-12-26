#!/usr/bin/env bash
# rama/promote.sh - git promover and the nightly refusals (module of git-rama.sh).
# Sourced by git-rama.sh after its option parsing; defines functions and constants only.
# why: set -euo pipefail and the variables shared between modules come from git-rama.sh
# shellcheck disable=SC2034,SC2119,SC2120,SC2164

# nightly_refuse: refuse git release / git publicar / git combinar on the nightly line.
# Arguments: the arguments of the command (looks for '--version <nightly>' too).
# Returns: 0 when nothing is nightly. Errors: dies with a hint to promote first.
nightly_refuse() {
	local cur a prev=""
	cur="$(current_branch || true)"
	for a in "$@"; do
		{ [ "$prev" = --version ] && [ "$a" = "$QS_BR_NIGHTLY" ]; } || [ "$a" = "--version=$QS_BR_NIGHTLY" ] && cur="$QS_BR_NIGHTLY"
		prev="$a"
	done
	is_nightly "$cur" || return 0
	die "'$QS_BR_NIGHTLY' has no version and is never released: move the OT into a version first: git promover <ot> --version <v>"
}

# promote_replay OLDPARENT NEWPARENT SRC: replay the commits of SRC that are not in OLDPARENT on top
# of NEWPARENT (a hook-free cherry-pick: tree merge plus commit-tree, message and author kept).
# Arguments: $1 old parent commit, $2 new parent commit, $3 source commit.
# Returns: 0 and prints the new tip; 1 when a commit conflicts (nothing is written to any ref).
promote_replay() {
	local oldp="$1" cur="$2" src="$3" c tree ntree
	while IFS= read -r c; do
		[ -n "$c" ] || continue
		ntree="$(git merge-tree --write-tree --merge-base="$c^" "$cur" "$c" 2>/dev/null)" || return 1
		ntree="${ntree%%$'\n'*}"
		tree="$(git rev-parse "$cur^{tree}")"
		[ "$ntree" != "$tree" ] || continue
		cur="$(
			GIT_AUTHOR_NAME="$(git log -1 --format=%an "$c")" GIT_AUTHOR_EMAIL="$(git log -1 --format=%ae "$c")" \
			GIT_AUTHOR_DATE="$(git log -1 --format=%aI "$c")" \
				git log -1 --format=%B "$c" | git commit-tree "$ntree" -p "$cur" -F -
		)"
	done < <(git rev-list --reverse --no-merges --topo-order "$oldp..$src")
	printf '%s' "$cur"
}

# cmd_promover OT --version V [-n]: move the nightly OT tree 'nightly/OT/...' to 'V/OT/...', every
# branch replayed on top of 'V/ORIGINAL' (children on top of their moved parent), then ONE atomic
# push creates the new branches and deletes the old ones (never a force push).
# Arguments: the OT, '--version <v>', optional '-n' (plan only).
# Returns: 0 when moved or planned. Errors: dies, with nothing changed, when the tree or the version
# ORIGINAL is missing, the working tree is dirty, a branch is checked out, the target exists, a
# commit conflicts or the push is refused.
cmd_promover() {
	local ot="" ver="" dry=0 a prev="" src="$QS_BR_NIGHTLY" base b n rest tipn oldp newp nb p
	local -a names=() news=() olds=() newt=() srcs=()
	for a in "$@"; do
		if [ "$prev" = --version ]; then
			ver="$a"
			prev=""
			continue
		fi
		case "$a" in
		--version) prev="$a" ;;
		--version=*) ver="${a#--version=}" ;;
		-n | --dry-run) dry=1 ;;
		*) ot="$a" ;;
		esac
	done
	[ -n "$ot" ] && [ -n "$ver" ] || die "usage: git promover <ot> --version <v> [-n]"
	printf '%s' "$ver" | grep -qE -- "$(_br_level_re 1)" || die "'$ver' is not a Semantic Versioning version"
	valid_branch_name "$src/$ot/$QS_BR_LEAF" >/dev/null || die "'$ot' is not a valid OT name"
	require_clean || die "working tree not clean: commit or stash first"
	fetch_origin
	base="$src/$QS_BR_LEAF"
	tipn="$(best_ref "$base" || true)"
	[ -n "$tipn" ] || die "'$base' does not exist (the base branch of the nightly line): git nightly --crear"
	best_ref "$ver/$QS_BR_LEAF" >/dev/null || die "'$ver/$QS_BR_LEAF' does not exist: create the version first (git np <version> from $QS_BR_MAINLINE)"
	mapfile -t names < <(all_branches | awk -v p="$src/$ot" '$0 == p || index($0, p "/") == 1' |
		awk -F/ '{print NF "\t" $0}' | sort -n | cut -f2)
	[ "${#names[@]}" -gt 0 ] || die "no branches under '$src/$ot'"
	for b in "${names[@]}"; do
		nb="$ver/${b#"$src"/}"
		valid_branch_name "$nb" >/dev/null || die "'$nb' is not a valid branch name"
		taken "$ver/$ot" && die "'$ver/$ot' already exists (as a branch or a folder of branches)"
		git worktree list --porcelain | grep -x "branch refs/heads/$b" >/dev/null && die "'$b' is checked out (a worktree): switch away first"
	done
	# why: everything is computed in memory first, so a conflict leaves the repository untouched
	for b in "${names[@]}"; do
		nb="$ver/${b#"$src"/}"
		p="$(parent_branch "$b")"
		if [ "$p" = "$base" ]; then
			oldp="$(git rev-parse "$tipn^{commit}")"
			newp="$(git rev-parse "$(best_ref "$ver/$QS_BR_LEAF")^{commit}")"
		else
			oldp="" newp=""
			for n in "${!names[@]}"; do
				[ "${names[$n]}" = "$p" ] && oldp="${srcs[$n]}" newp="${newt[$n]}"
			done
			[ -n "$oldp" ] || die "'$b': its parent '$p' is not part of the tree"
		fi
		rest="$(git rev-parse "$(best_ref "$b")^{commit}")"
		n="$(promote_replay "$oldp" "$newp" "$rest")" || die "'$b' conflicts with $ver/$QS_BR_LEAF; nothing was changed. Rebase it by hand inside $src first"
		srcs+=("$rest")
		newt+=("$n")
		news+=("$nb")
		olds+=("$b")
	done
	for n in "${!names[@]}"; do
		printf '  %s %-44s -> %s\n' "$([ "$dry" = 1 ] && echo '>' || echo '+')" "${olds[$n]}" "${news[$n]}"
	done
	if [ "$dry" = 1 ]; then
		say "dry run: ${#names[@]} branch(es) would move to '$ver/$ot'; nothing was changed"
		return 0
	fi
	if has_origin; then
		local -a refs=()
		for n in "${!names[@]}"; do
			refs+=("${newt[$n]}:refs/heads/${news[$n]}")
			exists_ref "refs/remotes/origin/${olds[$n]}" && refs+=(":refs/heads/${olds[$n]}")
		done
		GIT_TERMINAL_PROMPT=0 git push -q --atomic origin "${refs[@]}" </dev/null ||
			die "origin refused the move (nothing changed locally nor on origin)"
	fi
	for n in "${!names[@]}"; do
		git update-ref "refs/heads/${news[$n]}" "${newt[$n]}"
		has_origin && git branch -q --set-upstream-to="origin/${news[$n]}" "${news[$n]}" 2>/dev/null || true
	done
	for n in "${!names[@]}"; do
		exists_ref "refs/heads/${olds[$n]}" && git branch -q -D "${olds[$n]}"
	done
	say "moved ${#names[@]} branch(es): '$src/$ot' is now '$ver/$ot' (on top of $ver/$QS_BR_LEAF)"
}
