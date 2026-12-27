#!/usr/bin/env bash
# rama/combine.sh - git combinar (module of git-rama.sh).
# Sourced by git-rama.sh after its option parsing; defines functions and constants only.
# why: set -euo pipefail and the variables shared between modules come from git-rama.sh
# shellcheck disable=SC2034,SC2119,SC2120,SC2164

# --- git combinar --------------------------------------------------------------------------------
# State of one run, set by cmd_combinar: CB_BASE the develop commit, CB_GD the state folder, CB_WT
# the temporary worktree. Helpers return through CB_* variables when a subshell would lose them.
# CB_ARCHIVE holds "<branch><TAB><archive name><TAB><tip>" per combined RELEASE; CB_ROLLBACK is 1
# while the local branches are being moved (CB_HEAD_REF / CB_HEAD_SHA: where HEAD was); CB_PWD and
# CB_PREV_TRAP are restored when the run ends.
CB_BASE="" CB_GD="" CB_WT="" CB_REL="" CB_ONLY="" CB_OUT="" CB_CONFLICTS="" CB_FILES=""
CB_N=0 CB_M=0 CB_K=0 CB_J=0
CB_ARCHIVE=() CB_ROLLBACK=0 CB_HEAD_REF="" CB_HEAD_SHA="" CB_PWD="" CB_PREV_TRAP=""
# flow = squash: CB_UNION holds "<version><TAB><tip>" per combined RELEASE, oldest first (the
# sections the new entry unites); CB_TAGS "<tag><TAB><object>" per local version tag that git
# release put on a combined RELEASE tip (kept, never deleted, and pushed with the combined result)
CB_UNION=() CB_TAGS=() CB_MKTAG=()
# CB_TARGET the version being made and CB_DROPTAG the local tag an absorbed version of that number
# leaves; CB_STATE names the file that keeps a run stopped on a conflict
CB_TARGET="" CB_DROPTAG="" CB_STATE="" CB_BTREE="" CB_NTREE="" CB_COPY="" CB_MISSING="" CB_SHARED=""

# combine_union_notes [--write]: the CHANGELOG.md entry of the combined version with branches.flow
# = squash: qs.py release-notes --union over the '## <v>' section of each combined RELEASE, read on
# its tip (the reviewed text), in CB_UNION order. The inputs are written to a scratch folder of the
# work tree (the engine sees only the work tree) and removed afterwards.
# Arguments: extra options of release-notes (--write merges the entry into CHANGELOG.md); reads
# REL_VERSION (the combined version) and REL_TAG. Returns: the exit status of the engine.
combine_union_notes() {
	local entry v tags=()
	for entry in ${CB_UNION[@]+"${CB_UNION[@]}"}; do
		v="${entry%%$'\t'*}"
		[ "$v" = "$REL_VERSION" ] || tags+=("$(combine_absorbed_tag "$v")")
	done
	rel_union_notes combine_union_inputs ${tags[@]+--absorbed "${tags[@]}"} "$@"
}

# combine_absorbed_tag <version>: the release tag of an absorbed version (qs.release.<v>.tag, else the
# tag template), the one git release put on its RELEASE tip.
# Arguments: $1 the version. Output: the tag, no newline. Returns: 0.
combine_absorbed_tag() {
	git config "qs.release.$1.tag" 2>/dev/null || render_tag "$1/$QS_BR_LEAF"
}

# combine_union_inputs <root> <dir>: write the inputs of combine_union_notes into <dir>: the '## <v>'
# section of each combined RELEASE, in CB_UNION order, and its whole changelog: the squashes do not
# carry the sections of the combined versions, so the engine writes back those the result lacks.
# Called by rel_union_notes, whose arrays 'files' and 'union_opts' it fills.
# Arguments: $1 work tree root; $2 scratch folder, relative to it. Returns: 0.
combine_union_inputs() {
	local root="$1" dir="$2" entry v t n i=0 kept=()
	for entry in ${CB_UNION[@]+"${CB_UNION[@]}"}; do
		IFS=$'\t' read -r v t <<<"$entry"
		i=$((i + 1))
		n="$dir/$(printf '%02d' "$i")"
		REL_VERSION="$v" version_section "$t" >"$root/$n.md"
		files+=("$n.md")
		if [ -n "$QS_BR_CHANGELOG" ] && git cat-file -e "$t:$QS_BR_CHANGELOG" 2>/dev/null; then
			git show "$t:$QS_BR_CHANGELOG" >"$root/$n.full"
			kept+=("$v=$n.full")
		fi
	done
	[ "${#kept[@]}" -eq 0 ] || union_opts+=(--keep "${kept[@]}")
	return 0
}

# combine_source_tags <branch> <tip>: with branches.flow = squash, add to CB_TAGS the local tag git
# release put on the tip of a combined '<v>/RELEASE' (qs.release.<v>.tag, else the tag template),
# when it points at <tip>; a tag elsewhere is left out with a warning. The tag is kept: it and its
# changelog reference say where that work was done. The tag of the version whose number the result
# takes (CB_TARGET) is never pushed: it goes to CB_DROPTAG. Arguments: $1 the RELEASE branch; $2 its tip. Returns: 0; ends the script through die when
# origin has that tag on another commit (nothing is changed yet).
combine_source_tags() {
	local v tag remote src
	[ "${QS_BR_FLOW:-merge}" = squash ] || return 0
	v="$(branch_version "$1")"
	tag="$(git config "qs.release.$v.tag" 2>/dev/null || render_tag "$v/$QS_BR_LEAF")"
	if [ "$v" = "$CB_TARGET" ]; then
		exists_ref "refs/tags/$tag" || return 0
		CB_DROPTAG="$tag"
		echo "  tag:    $tag of $v is not pushed and is removed here: the combined release takes its number"
		return 0
	fi
	if ! exists_ref "refs/tags/$tag"; then
		# why: a version made keeps its tag; recreate it from the archived RELEASE, else the tip
		src="$2"
		exists_ref "refs/archive/$v/RELEASE" && src="$(git rev-parse "refs/archive/$v/RELEASE^{commit}")"
		git rev-parse -q --verify "$src^{commit}" >/dev/null || die "tag $tag of $v is missing and neither refs/archive/$v/RELEASE nor its RELEASE tip exists; nothing was changed"
		CB_MKTAG+=("$tag"$'\t'"$src")
		CB_TAGS+=("$tag"$'\t'"$src")
		return 0
	fi
	if [ "$(git rev-parse "refs/tags/$tag^{commit}")" != "$2" ]; then
		echo "[rama] WARN: tag $tag is not on the tip of $1: it is NOT pushed with the combined release." >&2
		echo "  To take it along: git tag -f -a -m 'Release $tag' $tag $(git rev-parse --short "$2"), then run git combinar again" >&2
		return 0
	fi
	if has_origin; then
		remote="$(git ls-remote origin "refs/tags/$tag^{}" "refs/tags/$tag" 2>/dev/null | awk 'END { print $1 }')"
		[ -z "$remote" ] || [ "$remote" = "$2" ] || die "tag $tag is on another commit on origin ($remote); nothing was changed"
	fi
	CB_TAGS+=("$tag"$'\t'"$(git rev-parse "refs/tags/$tag")")
}

# combine_cleanup: undo what a git combinar run leaves behind. When it stops while the local
# branches are being moved, the branches and HEAD go back to where they were (all-or-nothing); if
# the undo is rejected (a branch moved meanwhile) HEAD stays detached, with a warning and the
# manual steps, never a symbolic ref to a missing branch;
# then the temporary worktree and the scratch files are removed and the directory is restored.
# Arguments: none. Exit status: 0 always (it runs from the EXIT trap).
combine_cleanup() {
	local undone
	# why: first, out of the temporary worktree that is removed below
	if [ -n "$CB_PWD" ]; then cd "$CB_PWD" 2>/dev/null || true; fi
	if [ "$CB_ROLLBACK" = 1 ]; then
		CB_ROLLBACK=0
		undone=1
		if [ -s "$CB_GD/combine.undo" ] && ! git update-ref --stdin <"$CB_GD/combine.undo"; then
			undone=0
			echo "[rama] ERROR: could not put the branches back; the old tips are in $CB_GD/combine.undo.keep" >&2
			cp "$CB_GD/combine.undo" "$CB_GD/combine.undo.keep" 2>/dev/null || true
		fi
		# why: HEAD goes back to its branch only when the undo worked and that branch exists, so it
		# never points at a branch that is gone; otherwise it stays detached where it is
		if [ "$undone" = 1 ]; then
			git checkout -q --detach "$CB_HEAD_SHA" 2>/dev/null || true
			if [ -n "$CB_HEAD_REF" ] && exists_ref "$CB_HEAD_REF"; then git symbolic-ref HEAD "$CB_HEAD_REF" 2>/dev/null || true; fi
			echo "[rama] the branches and HEAD were put back as they were" >&2
		else
			git checkout -q --detach 2>/dev/null || git update-ref --no-deref HEAD "$CB_HEAD_SHA" 2>/dev/null || true
			echo "[rama] WARN: HEAD was left detached (it was on ${CB_HEAD_REF:-$CB_HEAD_SHA}) because a branch moved meanwhile." >&2
			echo "  Check git branch -a, put the branches back from $CB_GD/combine.undo.keep" >&2
			echo "  (git update-ref --stdin < that file), then run: git switch ${CB_HEAD_REF#refs/heads/}" >&2
		fi
	fi
	if [ -n "$CB_WT" ] && [ -e "$CB_WT" ] && [ ! -f "$CB_STATE" ]; then
		git worktree remove --force "$CB_WT" >/dev/null 2>&1 || rm -rf "$CB_WT"
	fi
	git worktree prune 2>/dev/null || true
	if [ -n "$CB_GD" ]; then rm -f "$CB_GD"/combine.idx "$CB_GD"/combine.log "$CB_GD"/combine.msg \
		"$CB_GD"/combine.tx "$CB_GD"/combine.undo "$CB_GD"/combine.undo.new; fi
	return 0
}

# combine_trap_set: run combine_cleanup on EXIT and then the EXIT trap that was already set, so a
# caller's trap is kept (chained, not replaced).
# Arguments: none. Exit status: 0.
combine_trap_set() {
	# why: 'trap -p' quotes the command as shell words; eval of 'set --' gives it back as it was
	eval "set -- $(trap -p EXIT)"
	CB_PREV_TRAP="${3:-}"
	# shellcheck disable=SC2016 # why: expanded when the trap fires, not now
	trap 'combine_cleanup; eval "$CB_PREV_TRAP"' EXIT
}

# combine_finish: end of a run that got this far: clean up, and give back the previous EXIT trap.
# Arguments: none. Exit status: 0.
combine_finish() {
	combine_cleanup
	if [ -n "$CB_PREV_TRAP" ]; then trap -- "$CB_PREV_TRAP" EXIT; else trap - EXIT; fi
	return 0
}

# combine_mainline_merge <commit>: whether the commit is a merge whose second parent is in
# develop (the mainline brought into a tree: never replayed).
# Arguments: $1 a commit. Exit status: 0 when it is such a merge, 1 otherwise.
combine_mainline_merge() {
	local p2
	p2="$(git rev-parse -q --verify "$1^2" 2>/dev/null)" || return 1
	git merge-base --is-ancestor "$p2" "$CB_BASE"
}

# combine_paths <tip>: the release files of a tree (its commits not in develop). Sets CB_REL to
# the paths its release commits (RELEASE_COMMITS_RX) changed, and CB_ONLY to those of them that
# no other commit of the tree changed. Both are newline-framed lists ("\npath\n...\n").
# Arguments: $1 the tip. Exit status: 0; a git error ends the script.
combine_paths() {
	local line rel=0 own=$'\n' f
	CB_REL=$'\n' CB_ONLY=$'\n'
	while IFS= read -r line; do
		case "$line" in
		$'\x01'*) if [[ ${line#$'\x01'} =~ $RELEASE_COMMITS_RX ]]; then rel=1; else rel=0; fi ;;
		'') ;;
		*) if [ "$rel" = 1 ]; then CB_REL="$CB_REL$line"$'\n'; else own="$own$line"$'\n'; fi ;;
		esac
	done < <(git -c core.quotePath=false log --no-merges --no-renames --format='%x01%s' --name-only "$1" "^$CB_BASE" --)
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		case "$own$CB_ONLY" in *$'\n'"$f"$'\n'*) ;; *) CB_ONLY="$CB_ONLY$f"$'\n' ;; esac
	done <<<"$CB_REL"
	return 0
}

# combine_normalize <commit> <paths>: the tree of the commit with each of the paths set to
# develop's version, or removed when develop lacks it (N() of the design: release files only
# release commits touched carry nothing worth replaying).
# Arguments: $1 a commit or tree; $2 a newline-framed list of paths.
# Output: the tree id. Exit status: 0; non-zero when git fails.
combine_normalize() {
	local f entry idx="$CB_GD/combine.idx"
	rm -f "$idx"
	git_idx "$idx" read-tree "$1"
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		entry="$(git ls-tree --full-tree "$CB_BASE" -- "$f")"
		if [ -n "$entry" ]; then # "<mode> <type> <id><TAB><path>"
			git_idx "$idx" update-index --add --cacheinfo "$(awk '{ print $1 "," $3; exit }' <<<"$entry"),$f"
		else git_idx "$idx" update-index --force-remove -- "$f"; fi
	done <<<"$2"
	git_idx "$idx" write-tree
	rm -f "$idx"
}

# combine_strip_section <tree> <version>: the tree with the '## <version>' section of the changelog,
# every release section develop lacks and their link definitions removed (flow = squash). The squash
# of an absorbed RELEASE then replays only what its OTs did to the rest of the file (a three-way
# merge by cherry-pick), without two trees adding sections at the same place; the combined entry and
# the removed sections are written back by combine_union_notes.
# why: git publicar uses it on one RELEASE without CB_BASE; nothing writes the other sections back
# there, so only the one of <version> goes.
# Arguments: $1 a tree id; $2 the version of the RELEASE. Output: the tree id (the same when the
# flow is not squash or the file is absent). Exit status: 0; non-zero when git fails.
combine_strip_section() {
	local idx="$CB_GD/combine.idx" blob have=""
	if [ "${QS_BR_FLOW:-merge}" != squash ] || [ -z "${QS_BR_CHANGELOG:-}" ] || ! git cat-file -e "$1:$QS_BR_CHANGELOG" 2>/dev/null; then
		printf '%s\n' "$1"
		return 0
	fi
	if [ -n "$CB_BASE" ] && git cat-file -e "$CB_BASE:$QS_BR_CHANGELOG" 2>/dev/null; then
		have="$(git show "$CB_BASE:$QS_BR_CHANGELOG" | tr -d '\r' | awk '/^## / { v = $2; gsub(/[][]/, "", v); printf "%s ", v }')"
	fi
	blob="$(git show "$1:$QS_BR_CHANGELOG" | awk -v own="$2" -v have=" $have" -v others="${CB_BASE:+1}" '
		/^## / { v = $2; gsub(/[][\r]/, "", v)
			skip = (v == own || (others && v ~ /^[0-9]+\.[0-9]+\.[0-9]+/ && !index(have, " " v " ")))
			if (skip) gone[v] = 1 }
		/^\[[^]]+\]:/ { if (!(substr($0, 2, index($0, "]") - 2) in gone)) print; next }
		!skip { print }' | git hash-object -w --stdin)"
	rm -f "$idx"
	git_idx "$idx" read-tree "$1"
	git_idx "$idx" update-index --cacheinfo "100644,$blob,$QS_BR_CHANGELOG"
	git_idx "$idx" write-tree
	rm -f "$idx"
}

# combine_take_mainline <tree> <ours> <merge base> <path>...: the merged tree with each conflicted
# path solved for develop: a three-way file merge that keeps develop's side of the conflicting
# hunks (git merge-file --theirs) and the other edits of <ours>; develop's file as it is when a
# side lacks it, and no file when develop has none.
# Arguments: $1 the merged tree (with conflict markers); $2 the tree side; $3 their merge base
#   (may be empty); $4... the conflicted release files.
# Output: the new tree id. Exit status: 0; non-zero when git fails.
combine_take_mainline() {
	local tree="$1" ours="$2" mb="$3" t="$CB_GD/combine" f mode blob
	shift 3
	rm -f "$t.idx"
	git_idx "$t.idx" read-tree "$tree"
	for f in "$@"; do
		mode="$(git ls-tree --full-tree "$CB_BASE" -- "$f" | awk '{ print $1 }')"
		if [ -z "$mode" ]; then
			git_idx "$t.idx" update-index --force-remove -- "$f"
			continue
		fi
		if [ -n "$mb" ] && git cat-file -e "$ours:$f" 2>/dev/null && git cat-file -e "$mb:$f" 2>/dev/null; then
			git cat-file blob "$ours:$f" >"$t.ours"
			git cat-file blob "$mb:$f" >"$t.base"
			git cat-file blob "$CB_BASE:$f" >"$t.theirs"
			# why: the exit status is the number of conflicts left; --theirs leaves none
			git merge-file -q -p --theirs "$t.ours" "$t.base" "$t.theirs" >"$t.out" || true
			blob="$(git hash-object -w "$t.out")"
		else blob="$(git rev-parse "$CB_BASE:$f")"; fi
		git_idx "$t.idx" update-index --add --cacheinfo "$mode,$blob,$f"
	done
	git_idx "$t.idx" write-tree
	rm -f "$t.idx" "$t.ours" "$t.base" "$t.theirs" "$t.out"
}

# combine_up_to_date <commit>: the commit with develop in it, without moving any branch. Sets
# CB_OUT to the commit itself when it contains develop, else to a temporary merge commit whose
# conflicts in release files (CB_REL of the commit) are solved for develop's side. Any other
# conflicted path goes to CB_CONFLICTS (one per line) and CB_OUT stays empty.
# Arguments: $1 a commit. Exit status: 0 on success; 1 when files other than release files
# conflict; a git error ends the script.
combine_up_to_date() {
	local c="$1" out tree f mb fixed=() rc=0
	CB_OUT="" CB_CONFLICTS=""
	if git merge-base --is-ancestor "$CB_BASE" "$c"; then
		CB_OUT="$c"
		return 0
	fi
	combine_paths "$c"
	out="$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$c" "$CB_BASE")" || rc=$?
	[ "$rc" -le 1 ] || die "git merge-tree failed on $(git rev-parse --short "$c") (Git 2.38 or newer is needed): $out"
	tree="$(sed -n 1p <<<"$out")"
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		case "$CB_REL" in *$'\n'"$f"$'\n'*) fixed+=("$f") ;; *) CB_CONFLICTS="$CB_CONFLICTS$f"$'\n' ;; esac
	done < <(sed 1d <<<"$out" | LC_ALL=C sort -u)
	[ -z "$CB_CONFLICTS" ] || return 1
	if [ "${#fixed[@]}" -gt 0 ]; then
		mb="$(git merge-base "$c" "$CB_BASE" | sed -n 1p)"
		tree="$(combine_take_mainline "$tree" "$c" "$mb" "${fixed[@]}")"
	fi
	CB_OUT="$(git commit-tree "$tree" -p "$c" -p "$CB_BASE" -m "Merge branch '$QS_BR_MAINLINE' (git combinar, temporary)")"
}

# combine_originals <tip>: the original RELEASE tips a combined RELEASE squashed, read from the
# 'Squashes: <branch> <sha>' lines of its chore(combine) commits that are not in develop.
# Arguments: $1 the tip. Output: "<branch> <sha>" lines, oldest first, each sha once; shas that no
# longer exist are left out with a warning. Exit status: 0.
combine_originals() {
	local b s seen=$'\n'
	while read -r b s; do
		case "$seen" in *$'\n'"$s"$'\n'*) continue ;; esac
		seen="$seen$s"$'\n'
		if qs_ref_exists "$s^{commit}"; then
			printf '%s %s\n' "$b" "$s"
		else echo "[rama] WARN: $b $s, named by a squash of $(git rev-parse --short "$1"), is gone: left out" >&2; fi
	done < <(git log --reverse --grep='^chore(combine)' --format=%B "$1" "^$CB_BASE" -- |
		sed -n 's/^Squashes: \([^ ]*\) \([0-9a-f]\{40\}\)[[:space:]]*$/\1 \2/p')
	return 0
}

# combine_tree_date <tip> <version>: when a tree was created, from author dates (a rebase or a
# cherry-pick keeps them; the committer date changes). A combined RELEASE (it has chore(combine)
# commits not in develop) takes the earliest author date of its squash commits: git combinar
# writes each squash with the date of what it squashes. Any other tree takes the author date of
# its version commit (the oldest one not in develop whose subject is the version subject of
# <version>, made by git np or git nueva-version), or of its oldest commit not in develop.
# Arguments: $1 the tip; $2 its version. Output: seconds since the epoch, or nothing when the tree
# has no commit of its own. Exit status: 0.
combine_tree_date() {
	local tip="$1" vs d
	vs="$(version_subject "$2")"
	d="$(git log --format=%at --grep='^chore(combine)' "$tip" "^$CB_BASE" -- | sort -n | sed -n 1p)"
	if [ -z "$d" ]; then
		# why: awk reads everything (no exit); an early exit would end git with SIGPIPE under pipefail
		d="$(git log --reverse --format='%at%x1f%s' "$tip" "^$CB_BASE" -- | awk -F'\037' -v s="$vs" '$2 == s && !n++ { print $1 }')"
	fi
	[ -n "$d" ] || d="$(git log --reverse --format=%at "$tip" "^$CB_BASE" -- | sed -n 1p)"
	printf '%s' "$d"
}

# combine_order_key <version> <tip> [<branch> <sha>]...: the creation order key of a tree: the
# earliest combine_tree_date of its tip and of the originals it squashed (the 'Squashes:' lines;
# the ones that are gone are not given, and the squash dates stand in for them), then how many
# commits not in develop they have together. A copy (git nueva-version) has a later version
# commit than its source, and more commits when both fall in the same second, so it sorts after.
# Arguments: $1 the version of the tree; $2 its tip; then pairs of original branch and sha.
# Output: "<seconds since the epoch><TAB><count>". Exit status: 0.
combine_order_key() {
	local d t tips=("$2")
	t="$(combine_tree_date "$2" "$1")"
	shift 2
	while [ "$#" -ge 2 ]; do
		tips+=("$2")
		d="$(combine_tree_date "$2" "$(branch_version "$1")")"
		if [ -n "$d" ] && { [ -z "$t" ] || [ "$d" -lt "$t" ]; }; then t="$d"; fi
		shift 2
	done
	printf '%s\t%s\n' "${t:-0}" "$(git rev-list --count "${tips[@]}" "^$CB_BASE" --)"
}

# combine_copy_point <tip> <earlier>...: where a tree was copied from one combined before it (git
# nueva-version): the newest commit of its first-parent line, not in develop, that an earlier tip
# contains.
# Arguments: $1 the tip; $2... the tips (and originals) already combined.
# Output: "<copy point> <earlier tip that contains it>", or nothing. Exit status: 0.
combine_copy_point() {
	local tip="$1" c d
	shift
	[ "$#" -gt 0 ] || return 0
	while IFS= read -r c; do
		for d in "$@"; do
			if git merge-base --is-ancestor "$c" "$d"; then
				printf '%s %s\n' "$c" "$d"
				return 0
			fi
		done
	done < <(git rev-list --first-parent "$tip" "^$CB_BASE" --)
	return 0
}

# combine_contains <later> <earlier>: whether a RELEASE already holds the work of another one it
# shares no squashed history with, so the earlier one must not be squashed again (a RELEASE built
# on the earlier one keeps its own squash: see combine_counts). True when the earlier tip is not
# an ancestor of the later and either every own commit of the earlier one that the later lacks
# (not in develop; no release commit, no mainline merge) is named in a message of the later
# history (the 'Commits:' list of the squash that merged it in), or the two share no history
# beyond develop and applying the earlier one's changes on the later one merges cleanly and
# changes nothing.
# Arguments: $1 the later tip; $2 the earlier tip. Exit status: 0 when contained, 1 otherwise.
combine_contains() {
	local later="$1" earlier="$2" h s mb out bodies="" n=0
	if git merge-base --is-ancestor "$earlier" "$later"; then return 1; fi
	bodies="$(git log --format=%B "$later" "^$CB_BASE" --)"
	while IFS=$'\x1f' read -r h s; do
		combine_mainline_merge "$h" && continue
		[[ $s =~ $RELEASE_COMMITS_RX ]] && continue
		git merge-base --is-ancestor "$h" "$later" && continue
		grep -q -- "^- ${h:0:7}" <<<"$bodies" || {
			n=-1
			break
		}
		n=$((n + 1))
	done < <(git log --format='%H%x1f%s' "$earlier" "^$CB_BASE" --)
	[ "$n" -gt 0 ] && return 0
	mb="$(git merge-base "$earlier" "$later" | sed -n 1p)"
	if [ -n "$mb" ] && ! git merge-base --is-ancestor "$mb" "$CB_BASE"; then return 1; fi
	mb="$(git merge-base "$earlier" "$CB_BASE" | sed -n 1p)"
	[ -n "$mb" ] || return 1
	out="$(git merge-tree --write-tree --no-messages "--merge-base=$mb" "$later" "$earlier" 2>/dev/null)" || return 1
	[ "$(sed -n 1p <<<"$out")" = "$(git rev-parse "$later^{tree}")" ]
}

# combine_only_release_after <source> <copy point>: whether all the source tree got after the copy
# point (and develop lacks) is release commits and mainline merges.
# Arguments: $1 the source tip; $2 the copy point. Exit status: 0 when so, 1 otherwise.
combine_only_release_after() {
	local h s
	while IFS=$'\x1f' read -r h s; do
		[[ $s =~ $RELEASE_COMMITS_RX ]] && continue
		combine_mainline_merge "$h" || return 1
	done < <(git log --format='%H%x1f%s' "$1" "^$2" "^$CB_BASE" --)
	return 0
}

# combine_counts <tip> <exclude>...: what the squash of one RELEASE takes and drops. Sets CB_N (own
# commits squashed), CB_M (mainline merges), CB_K (release commits) and CB_J (commits an earlier
# tree already brought).
# Arguments: $1 the tip; $2... the tips already combined. Exit status: 0.
combine_counts() {
	local tip="$1" h s e all ex=()
	shift
	for e in "$@"; do ex+=("^$e"); done
	CB_N=0 CB_M=0 CB_K=0
	all="$(git rev-list --count "$tip" "^$CB_BASE" --)"
	while IFS=$'\x1f' read -r h s; do
		if combine_mainline_merge "$h"; then
			CB_M=$((CB_M + 1))
		elif [[ $s =~ $RELEASE_COMMITS_RX ]]; then
			CB_K=$((CB_K + 1))
		else CB_N=$((CB_N + 1)); fi
	done < <(git log --format='%H%x1f%s' "$tip" "^$CB_BASE" ${ex[@]+"${ex[@]}"} --)
	CB_J=$((all - CB_N - CB_M - CB_K))
}

# combine_subject <version>: the subject of the squash of one version, within the subject limit.
# Arguments: $1 the version. Output: the subject. Exit status: 0.
combine_subject() {
	local s="chore(combine): $1 changes"
	[ "${#s}" -le "${QS_COMMIT_SUBJECT_MAX:-50}" ] || s="chore(combine): $1"
	[ "${#s}" -le "${QS_COMMIT_SUBJECT_MAX:-50}" ] || s="chore: combine $1"
	printf '%s' "$s"
}

# combine_message <version> <tip> <squashes> <exclude>...: the message of the squash of one
# RELEASE. The body lists, oldest first, the subjects of its own first-parent commits that are not
# release commits or mainline merges (with the OT of their 'Refs:' line); an earlier squash
# (a combined RELEASE) contributes its own list. Then the Files: block in CB_FILES (flow = squash;
# empty otherwise) and the 'Squashes:' lines.
# Arguments: $1 the version; $2 its tip; $3 the 'Squashes: ...' lines; $4... the tips already
# combined. Output: the message. Exit status: 0.
combine_message() {
	local v="$1" tip="$2" sq="$3" h s e src ot lines="" ex=()
	shift 3
	for e in "$@"; do ex+=("^$e"); done
	while IFS=$'\x1f' read -r h s; do
		[[ $s =~ $RELEASE_COMMITS_RX ]] && continue
		combine_mainline_merge "$h" && continue
		if [[ $s =~ ^chore\(combine\) ]]; then
			lines="$lines$(git log -1 --format=%B "$h" | grep '^- ' || true)"$'\n'
			continue
		fi
		src="$(git log -1 --format=%B "$h" | sed -n 's/^Refs: \([^ ]*\) -> .*/\1/p' | sed -n 1p)"
		ot=""
		case "$src" in */*/*) ot="$(branch_ot "$src")" ;; esac
		lines="$lines- $s${ot:+ (OT $ot)}"$'\n'
	done < <(git log --first-parent --reverse --format='%H%x1f%s' "$tip" "^$CB_BASE" ${ex[@]+"${ex[@]}"} --)
	combine_subject "$v"
	printf '\n\n'
	lines="$(grep -v '^$' <<<"$lines" || true)"
	[ -z "$lines" ] || printf '%s\n\n' "$lines"
	[ -z "$CB_FILES" ] || printf '%s\n\n' "$CB_FILES"
	printf '%s\n' "$sq"
}

# combine_archive_plan <branch> <tip>...: the archive name of each combined RELEASE
# ('unmerged/<branch>': kept, not deleted, so the changelog refs and the 'Squashes:' shas still
# resolve), added to CB_ARCHIVE, and the plan printed: what is renamed locally and on origin
# (there the old name is deleted). Nothing is changed yet.
# Arguments: pairs of RELEASE branch and tip. Output: the plan lines.
# Exit status: 0; ends the script through die when no free name is left.
combine_archive_plan() {
	local b new
	REL_PLANNED=$'\n' CB_ARCHIVE=() CB_TAGS=() CB_MKTAG=() CB_DROPTAG=""
	while [ "$#" -ge 2 ]; do
		b="$1"
		new="$(archive_name "$b")" || die "no free name to set '$b' aside; nothing was changed"
		REL_PLANNED="$REL_PLANNED$new"$'\n'
		CB_ARCHIVE+=("$b"$'\t'"$new"$'\t'"$2")
		combine_source_tags "$b" "$2"
		if exists_ref "refs/heads/$b"; then echo "  local:  $b -> $new"; else echo "  local:  $new (copy of origin/$b)"; fi
		if has_origin && exists_ref "refs/remotes/origin/$b"; then
			echo "  origin: $b -> $new  (renamed on origin: $b is deleted there)"
		fi
		shift 2
	done
	for b in ${CB_TAGS[@]+"${CB_TAGS[@]}"}; do echo "  tag:    ${b%%$'\t'*} kept on its RELEASE tip$(has_origin && echo " (pushed with the combined release)")"; done
	echo "  local:  $REL_RELEASE $(if exists_ref "refs/heads/$REL_RELEASE"; then echo "moves to the combined result"; else echo "created"; fi)"
	if has_origin; then echo "  origin: $REL_RELEASE pushed; all origin changes in one atomic push, at the end"; fi
}

# combine_apply <result>: move the local branches in one transaction (git update-ref --stdin):
# REL_RELEASE to the result, each CB_ARCHIVE entry renamed, then check out REL_RELEASE. HEAD is
# detached first; the undo file (combine.undo) is written before any branch moves, and while
# CB_ROLLBACK is 1 a failure puts every branch and HEAD back (combine_cleanup, from the EXIT
# trap; if a branch moved meanwhile and the undo is rejected, HEAD stays detached with a warning).
# Arguments: $1 the combined result. Exit status: 0; ends the script through die on a failure,
# with nothing changed.
combine_apply() {
	local res="$1" tx="$CB_GD/combine.tx" undo="$CB_GD/combine.undo" old entry b new t
	for entry in ${CB_MKTAG[@]+"${CB_MKTAG[@]}"}; do
		IFS=$'\t' read -r b t <<<"$entry"
		git tag -a -m "Release $b (recreated by git combinar)" "$b" "$t" || die "could not recreate tag $b; nothing was changed"
	done
	: >"$tx"
	: >"$undo.new"
	for entry in ${CB_ARCHIVE[@]+"${CB_ARCHIVE[@]}"}; do
		IFS=$'\t' read -r b new t <<<"$entry"
		printf 'create refs/heads/%s %s\n' "$new" "$t" >>"$tx"
		printf 'delete refs/heads/%s %s\n' "$new" "$t" >>"$undo.new"
		if [ "$b" != "$REL_RELEASE" ] && exists_ref "refs/heads/$b"; then
			old="$(git rev-parse "refs/heads/$b")"
			printf 'delete refs/heads/%s %s\n' "$b" "$old" >>"$tx"
			printf 'create refs/heads/%s %s\n' "$b" "$old" >>"$undo.new"
		fi
	done
	if exists_ref "refs/heads/$REL_RELEASE"; then
		old="$(git rev-parse "refs/heads/$REL_RELEASE")"
		printf 'update refs/heads/%s %s %s\n' "$REL_RELEASE" "$res" "$old" >>"$tx"
		printf 'update refs/heads/%s %s %s\n' "$REL_RELEASE" "$old" "$res" >>"$undo.new"
	else
		printf 'create refs/heads/%s %s\n' "$REL_RELEASE" "$res" >>"$tx"
		printf 'delete refs/heads/%s %s\n' "$REL_RELEASE" "$res" >>"$undo.new"
	fi
	CB_HEAD_REF="$(git symbolic-ref -q HEAD || true)"
	CB_HEAD_SHA="$(git rev-parse HEAD)"
	# why: the undo file is complete on disk before any branch moves, so a kill at any point leaves it
	mv "$undo.new" "$undo"
	CB_ROLLBACK=1
	# why: a branch checked out here may be renamed; a detached HEAD at the same commit leaves the
	# work tree as it is
	git checkout -q --detach || die "could not detach HEAD; nothing was changed"
	# why: the transaction is all or nothing, so when it fails there is nothing to undo
	git update-ref --stdin <"$tx" || {
		rm -f "$undo"
		die "could not move the local branches; nothing was changed"
	}
	git checkout -q "$REL_RELEASE" || die "could not check out $REL_RELEASE; nothing was changed"
	CB_ROLLBACK=0
	rm -f "$undo" "$tx"
}

# combine_push: publish the local result on origin in one atomic push (git push --atomic): the new
# REL_RELEASE, and each combined RELEASE that origin has renamed to its archive name. Every ref
# origin had is protected by --force-with-lease with the value last fetched. A failure keeps the
# local result and prints the push to run by hand.
# Arguments: none. Output: progress. Exit status: 0 when pushed or there is no origin; ends the
# script through die when the push fails.
combine_push() {
	local entry b new t n=0 args=() lease=()
	has_origin || return 0
	args=("refs/heads/$REL_RELEASE:refs/heads/$REL_RELEASE")
	if exists_ref "refs/remotes/origin/$REL_RELEASE"; then
		lease+=("--force-with-lease=refs/heads/$REL_RELEASE:$(git rev-parse "refs/remotes/origin/$REL_RELEASE")")
	fi
	for entry in ${CB_TAGS[@]+"${CB_TAGS[@]}"}; do
		args+=("refs/tags/${entry%%$'\t'*}:refs/tags/${entry%%$'\t'*}")
	done
	for entry in ${CB_ARCHIVE[@]+"${CB_ARCHIVE[@]}"}; do
		IFS=$'\t' read -r b new t <<<"$entry"
		exists_ref "refs/remotes/origin/$b" || continue
		args+=("$t:refs/heads/$new")
		n=$((n + 1))
		if [ "$b" != "$REL_RELEASE" ]; then
			args+=(":refs/heads/$b")
			lease+=("--force-with-lease=refs/heads/$b:$(git rev-parse "refs/remotes/origin/$b")")
		fi
	done
	if ! git push -q --atomic -u origin ${lease[@]+"${lease[@]}"} "${args[@]}"; then
		cat >&2 <<EOF
[rama] the push to origin failed: origin is unchanged; the local result is kept ($REL_RELEASE, and
  the combined RELEASE branches renamed locally). When origin accepts pushes again, run:
  git push --atomic -u origin ${lease[*]} ${args[*]}
  Then review $QS_BR_CHANGELOG on $REL_RELEASE and run git publicar --version $(branch_version "$REL_RELEASE").
EOF
		die "push to origin failed"
	fi
	say "origin: $REL_RELEASE pushed; $n RELEASE branch(es) renamed there"
}

# combine_stale_help: how to bring develop into a RELEASE by hand when combinar cannot do it.
# Arguments: none. Output: the suggested resolution, on stderr. Exit status: 0.
combine_stale_help() {
	cat >&2 <<EOF
  Then resolve: $QS_BR_CHANGELOG keeps the entries of both sides in semver order; $QS_BR_VERSION_FILE and
  the pom version keep the RELEASE version (the qs-version merge driver does it); the README badge
  and CITATION.cff keep the RELEASE version; other files are real conflicts: fix them by hand.
  Commit the merge and run git combinar again.
EOF
}

# combine_history <tip>: every commit of a RELEASE that develop lacks, followed through the
# 'Squashed:' and 'Squashes:' lines to the commits each squash stands for (an OT RELEASE that is
# gone is read from its hidden ref, branches.ot_ref).
# Arguments: $1 the tip. Output: "<commit><TAB><expanded>" lines, one per commit; <expanded> is 1
# when everything the commit squashed was found. Exit status: 0.
combine_history() {
	local queue=("$1") c h b sha ref i=0
	local -A seen=() squash=() lost=()
	while [ "$i" -lt "${#queue[@]}" ]; do
		c="${queue[$i]}"
		i=$((i + 1))
		while IFS= read -r h; do seen[$h]=1; done < <(git rev-list "$c" "^$CB_BASE" --)
		while read -r h b sha; do
			if ! qs_ref_exists "$sha^{commit}"; then
				ref=""
				case "$b" in */*/*) ref="$(render_ot_ref "${b%/*}")" ;; esac
				if [ -n "$ref" ] && qs_ref_exists "$ref^{commit}"; then
					sha="$(git rev-parse "$ref^{commit}")"
				else
					lost[$h]=1
					continue
				fi
			fi
			squash[$h]=1
			case " ${queue[*]} " in *" $sha "*) ;; *) queue+=("$sha") ;; esac
		done < <(git log --format='%x01%H%n%B' "$c" "^$CB_BASE" -- |
			awk '/^\001/ { h = substr($0, 2); next } /^Squashe[ds]: [^ ]+ [0-9a-f]+[ \t\r]*$/ { sub(/\r$/, ""); print h, $2, $3 }')
	done
	for h in "${!seen[@]}"; do
		if [ -n "${squash[$h]:-}" ] && [ -z "${lost[$h]:-}" ]; then printf '%s\t1\n' "$h"; else printf '%s\t0\n' "$h"; fi
	done
}

# combine_own_content <commit>: whether a commit carries work of its own: any commit but a release
# commit, a squash whose originals are read instead, a mainline merge or a merge git does alone.
# Arguments: $1 the commit; $2 1 when its originals were found. Exit status: 0 when it does.
combine_own_content() {
	local s out
	[ "$2" = 0 ] || return 1
	s="$(git log -1 --format=%s "$1")"
	[[ $s =~ $RELEASE_COMMITS_RX ]] && return 1
	git rev-parse -q --verify "$1^2" >/dev/null || return 0
	combine_mainline_merge "$1" && return 1
	out="$(git merge-tree --write-tree --no-messages "$1^1" "$1^2" 2>/dev/null)" || return 0
	[ "$(sed -n 1p <<<"$out")" != "$(git rev-parse "$1^{tree}")" ]
}

# combine_patch_ids: the stable patch id of each commit read from standard input.
# Arguments: none; commit ids on stdin. Output: "<patch id> <commit>" lines. Exit status: 0.
combine_patch_ids() {
	git log --no-walk --stdin -p --no-renames --format='commit %H' | git patch-id --stable
}

# combine_missing <container> <version tip>: the work of a version that a container does not
# prove to have: a commit counts as present when the container history holds it, holds a commit
# with the same patch, or lists it in a message ('Commits:' of a squash). Sets CB_MISSING to
# "<short sha> <subject>" lines and CB_SHARED to the work commits the container holds as the very
# same commit.
# Arguments: $1 the container tip; $2 the tip of the version. Exit status: 0 when the version has
# work and all of it is there, 1 otherwise.
combine_missing() {
	local h x id n=0 bodies="" want=()
	local -A has=() ids=()
	CB_MISSING="" CB_SHARED=""
	while IFS=$'\t' read -r h x; do has[$h]=1; done < <(combine_history "$1")
	bodies="$(printf '%s\n' "${!has[@]}" | git log --no-walk --stdin --format=%B)"
	while IFS=$'\t' read -r h x; do
		combine_own_content "$h" "$x" || continue
		n=$((n + 1))
		if [ -n "${has[$h]:-}" ]; then
			CB_SHARED="$CB_SHARED$h"$'\n'
		else grep -q -- "^- ${h:0:7}" <<<"$bodies" || want+=("$h"); fi
	done < <(combine_history "$2")
	if [ "${#want[@]}" -gt 0 ]; then
		while read -r id h; do ids[$id]=1; done < <(printf '%s\n' "${!has[@]}" | combine_patch_ids)
		for h in "${want[@]}"; do
			id="$(printf '%s\n' "$h" | combine_patch_ids | cut -d' ' -f1)"
			[ -n "$id" ] && [ -n "${ids[$id]:-}" ] && continue
			CB_MISSING="$CB_MISSING$(git log -1 --format='%h %s' "$h")"$'\n'
		done
	fi
	[ "$n" -gt 0 ] && [ -z "$CB_MISSING" ]
}

# combine_holds <container> <version tip> <declared> [<original>...]: whether the container proves
# it holds all the work of a version, so the version is not squashed. When the container grew from
# the version in the git graph, the copy logic (only what was added since is squashed) handles it,
# unless both hold a same work commit beyond the point it grew from, which that logic would apply
# twice, or the version was declared with --contenida.
# Arguments: $1 the container tip; $2 the version tip; $3 1 when declared; $4... the originals the
# version squashed. Exit status: 0 when so, 1 otherwise; CB_MISSING holds what is not proven.
combine_holds() {
	local c="$1" t="$2" declared="$3" cp h
	shift 3
	CB_MISSING=""
	combine_contains "$c" "$t" && return 0
	if [ "$declared" = 1 ]; then
		git merge-base --is-ancestor "$t" "$c" && return 0
	else
		git merge-base --is-ancestor "$t" "$c" && return 1
		cp="$(combine_copy_point "$c" "$t" "$@")"
		if [ -n "$cp" ]; then
			combine_missing "$c" "$t" || return 1
			while IFS= read -r h; do
				[ -z "$h" ] || git merge-base --is-ancestor "$h" "${cp%% *}" || return 0
			done <<<"$CB_SHARED"
			return 1
		fi
	fi
	combine_missing "$c" "$t"
}

# combine_change <branch> <tip> <up-to-date commit> [<earlier tip>...]: what one RELEASE applies:
# sets CB_BTREE to the tree its changes start from (develop, or the point it was copied from an
# earlier tree), CB_NTREE to the tree with them and CB_COPY to that copy point (else empty).
# Arguments: $1 the branch; $2 its tip; $3 the tip with develop in it; $4... the tips and originals
# already applied. Exit status: 0; ends the script through die when the copy source conflicts
# with develop.
combine_change() {
	local r="$1" t="$2" up="$3" cp c d src only
	shift 3
	combine_paths "$t"
	only="$CB_ONLY"
	CB_BTREE="$(git rev-parse "$CB_BASE^{tree}")" CB_COPY=""
	cp="$(combine_copy_point "$t" "$@")"
	if [ -n "$cp" ]; then
		read -r c d <<<"$cp"
		# why: the source's own develop merge holds the resolution when it only added release commits
		if combine_only_release_after "$d" "$c"; then src="$d"; else src="$c"; fi
		if ! combine_up_to_date "$src"; then
			echo "[rama] $r is a copy of an earlier tree ($(git rev-parse --short "$c")) that conflicts with $QS_BR_MAINLINE in:" >&2
			sed '/^$/d; s/^/    /' <<<"$CB_CONFLICTS" >&2
			die "nothing was changed. Merge $QS_BR_MAINLINE into the RELEASE it was copied from, or combine fewer"
		fi
		CB_BTREE="$(combine_normalize "$CB_OUT" "$only")" CB_COPY="$c"
	fi
	CB_NTREE="$(combine_strip_section "$(combine_normalize "$up" "$only")" "$(branch_version "$r")")"
}

# combine_simulate <branch> <base tree> <tree>...: apply the changes of each RELEASE in memory, in
# order, and name every conflict as "<earlier version>, <version>, <file>" (the latest earlier
# version that changed the file; develop when none did). A conflicted file takes the incoming
# content so that the rest of the simulation goes on.
# Arguments: triples of branch, base tree and changed tree. Output: the conflict lines.
# Exit status: 0; a git error ends the script.
combine_simulate() {
	local acc r base new p s a out rc f i who entry idx="$CB_GD/combine.idx" applied=()
	acc="$(git rev-parse "$CB_BASE^{tree}")"
	while [ "$#" -ge 3 ]; do
		r="$1" base="$2" new="$3"
		shift 3
		p="$(git commit-tree "$base" -m "git combinar: simulation (temporary)")"
		s="$(git commit-tree "$new" -p "$p" -m "git combinar: simulation (temporary)")"
		a="$(git commit-tree "$acc" -p "$p" -m "git combinar: simulation (temporary)")"
		rc=0
		out="$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$a" "$s")" || rc=$?
		[ "$rc" -le 1 ] || die "git merge-tree failed (Git 2.38 or newer is needed): $out"
		acc="$(sed -n 1p <<<"$out")"
		if [ "$rc" = 1 ]; then
			rm -f "$idx"
			git_idx "$idx" read-tree "$acc"
			while IFS= read -r f; do
				[ -n "$f" ] || continue
				who="$QS_BR_MAINLINE"
				for ((i = 0; i < ${#applied[@]}; i += 3)); do
					git diff --quiet "${applied[i + 1]}" "${applied[i + 2]}" -- "$f" || who="$(branch_version "${applied[i]}")"
				done
				echo "  conflict: $who, $(branch_version "$r"), $f"
				entry="$(git ls-tree --full-tree "$new" -- "$f")"
				if [ -n "$entry" ]; then
					git_idx "$idx" update-index --add --cacheinfo "$(awk '{ print $1 "," $3; exit }' <<<"$entry"),$f"
				else git_idx "$idx" update-index --force-remove -- "$f"; fi
			done < <(sed 1d <<<"$out" | LC_ALL=C sort -u)
			acc="$(git_idx "$idx" write-tree)"
			rm -f "$idx"
		fi
		applied+=("$r" "$base" "$new")
	done
}

# combine_state_get <key>: the values of the lines of a stopped run that start with <key>.
# Arguments: $1 the key. Output: one value per line; nothing without a state file. Returns: 0.
combine_state_get() {
	[ -f "$CB_STATE" ] || return 0
	awk -v k="$1" '$1 == k { print substr($0, length(k) + 2) }' "$CB_STATE"
}

# combine_touched: whether the folder of a stopped run holds work of the human: a conflicted file
# was edited or added, or an earlier resolution is already in the recorded commits.
# Arguments: none; reads CB_STATE and CB_WT. Exit status: 0 when it does, 1 otherwise.
combine_touched() {
	local h f
	[ -z "$(combine_state_get solved)" ] || return 0
	while read -r h f; do
		[ -n "$(git -C "$CB_WT" ls-files -u -- "$f")" ] || return 0
		[ ! -e "$CB_WT/$f" ] || [ "$(git -C "$CB_WT" hash-object -- "$f")" = "$h" ] || return 0
	done < <(combine_state_get file)
	return 1
}

# combine_stop_print <branch> <file>...: say where a conflict waits and how to go on.
# Arguments: $1 the RELEASE branch; $2... the conflicted files. Output: the steps, on stderr.
# Returns: 0.
combine_stop_print() {
	local r="$1"
	shift
	echo "[rama] $r conflicts with the RELEASE branches before it in:" >&2
	printf '    %s\n' "$@" >&2
	echo "  No branch moved and nothing was changed on origin. Solve the files in" >&2
	echo "    $CB_WT" >&2
	echo "  add them there (git -C '$CB_WT' add <file>) and run the same git combinar command again;" >&2
	echo "  git combinar --abortar drops this temporary work." >&2
}

# combine_resolved <branch>: check that the conflict of a stopped run is solved and added: no
# unmerged entry, no conflict marker in the listed files and no change left out of the index.
# Arguments: $1 the RELEASE branch. Exit status: 0; ends the script through die otherwise.
combine_resolved() {
	local f files=() left=()
	while read -r _ f; do files+=("$f"); done < <(combine_state_get file)
	mapfile -t left < <(git -C "$CB_WT" -c core.quotePath=false diff --name-only | sort -u)
	if [ "${#left[@]}" -eq 0 ] && [ "${#files[@]}" -gt 0 ]; then
		mapfile -t left < <(git -C "$CB_WT" -c core.quotePath=false grep --cached -l -E '^(<<<<<<<|>>>>>>>) ' -- "${files[@]}" || true)
	fi
	[ "${#left[@]}" -eq 0 ] && return 0
	combine_stop_print "$1" "${left[@]}"
	die "the conflict is not solved yet; nothing was changed"
}

# combine_abort: drop the temporary work of a stopped run (git combinar --abortar).
# Arguments: none; reads CB_GD and CB_STATE. Returns: 0.
combine_abort() {
	local wt="$CB_GD/combine-wt"
	if [ ! -f "$CB_STATE" ] && [ ! -e "$wt" ]; then
		say "no stopped git combinar: nothing to drop"
		return 0
	fi
	[ ! -e "$wt" ] || git worktree remove --force "$wt" >/dev/null 2>&1 || rm -rf "$wt"
	git worktree prune 2>/dev/null || true
	rm -f "$CB_STATE"
	say "temporary work of the stopped git combinar dropped; branches and origin were not changed"
}

# git combinar: join several '<v>/RELEASE' branches into '<target>/RELEASE'. The result starts at
# develop and gets, oldest tree first, one squash commit per RELEASE with only its own changes
# (no develop content, no release commits, nothing an earlier tree brought), then the version,
# changelog and readme commits of the target. The CHANGELOG.md entry is built from the original
# histories. The joined RELEASE branches are kept as 'unmerged/<v>/RELEASE', locally and on origin.
# All or nothing: every commit (squashes and release commits) is made in a temporary worktree
# first; then the local branches move in one transaction (put back on any failure), and last
# origin gets one atomic push.
# A version whose work another chosen one provably holds is not squashed. A conflict between
# RELEASE branches stops the run and keeps the temporary worktree: the same command continues
# once the files are added there, --abortar drops it.
# Arguments: --version <v>, --incluir <v1,v2...>, --contenida <v1,v2...>, --abortar and --yes
# (global). Output: plan and progress.
# Exit status: 0 on success; 1 (through die) on a bad argument, a conflict or a failed step, with
# no branch moved; when only the push to origin fails, the local result is kept and the push to
# run by hand is printed.
cmd_combinar() {
	local target="" incl="" held="" rels=() chosen=() ordered=() done_tips=() links=() r t c bad=0 abort=0
	local ntree p s h tree sq made here wt b m res pairs=() sims=() sim_tips=() files=() f d miss best plan state=0 stopped="" head out
	local -A tip=() up=() orig=() okey=() covered=() decl=() btrees=() ntrees=() copies=() done_heads=()
	while [ "$#" -gt 0 ]; do
		case "$1" in
		--version)
			target="${2:?--version needs a version}"
			shift
			;;
		--version=*) target="${1#--version=}" ;;
		--incluir | --include)
			incl="${2:?$1 needs versions}"
			shift
			;;
		--incluir=* | --include=*) incl="${1#*=}" ;;
		--contenida | --contained)
			held="${2:?$1 needs versions}"
			shift
			;;
		--contenida=* | --contained=*) held="${1#*=}" ;;
		--abortar | --abort) abort=1 ;;
		*) die "unknown argument '$1' (combinar: --version <v>, --incluir <v1,v2...>, --contenida <v1,v2...>, --abortar, --yes)" ;;
		esac
		shift
	done
	CB_GD="$(git rev-parse --absolute-git-dir)/quality-suite"
	CB_STATE="$CB_GD/combine-state"
	if [ "$abort" = 1 ]; then
		combine_abort
		return 0
	fi
	require_clean || die "working tree not clean: commit or stash first"
	CB_PWD="$PWD"
	combine_trap_set
	# why: the index and tree paths below are relative to the top of the work tree (combine_cleanup
	# goes back to CB_PWD)
	cd "$(git rev-parse --show-toplevel)"
	fetch_origin
	CB_BASE="$(best_ref "$QS_BR_MAINLINE" || true)"
	[ -n "$CB_BASE" ] || die "'$QS_BR_MAINLINE' does not exist"
	CB_BASE="$(git rev-parse "$CB_BASE^{commit}")"
	mapfile -t rels < <(release_branches)
	[ "${#rels[@]}" -ge 2 ] || die "combinar needs two or more RELEASE branches (now: ${rels[*]:-none}); prepare them with git release --version <v>"
	for r in "${rels[@]}"; do
		t="$(branch_tip "$r")"
		[ "$t" = diverged ] && die "$r: local and origin diverged; pull it first"
		tip[$r]="$t"
	done
	# which ones: --incluir, or a yes/no question for each
	for r in "${rels[@]}"; do
		if [ -n "$incl" ]; then
			case ",$incl," in *",$(branch_version "$r"),"* | *",$r,"*) chosen+=("$r") ;; esac
		elif confirm "Combine $r ($(git rev-list --count --no-merges "${tip[$r]}" "^$CB_BASE") commit(s))?"; then
			chosen+=("$r")
		fi
	done
	[ "${#chosen[@]}" -ge 2 ] || die "choose two or more RELEASE branches to combine (chosen: ${chosen[*]:-none})"
	if [ -z "$target" ]; then
		[ "$YES" = 1 ] && die "--yes needs --version <version of the combined release>"
		printf 'Version of the combined release (e.g. %s): ' "$(next_version patch)" >/dev/tty
		read -r target </dev/tty || target=""
	fi
	printf '%s' "$target" | grep -qE -- "$(_br_level_re 1)" || die "'$target' is not a version of the branch model (semver: 6.22.7)"
	REL_RELEASE="$target/$QS_BR_RELEASE_LEAF"
	CB_TARGET="$target"
	if has_origin; then
		t="$(render_tag "$target/$QS_BR_LEAF")"
		out="$(git ls-remote origin "refs/tags/$t")" || die "origin cannot be reached; nothing was changed"
		[ -z "$out" ] || die "tag $t is already on origin: choose another version number; nothing was changed"
	fi
	for r in "${chosen[@]}"; do
		[ "${QS_BR_FLOW:-merge}" = squash ] && [ "$(branch_version "$r")" = "$target" ] || continue
		out="$QS_BR_DELIVERY"
		if [ "$out" = auto ]; then
			out="$(qs_delivery_resolve "$QS_BR_MAINLINE" | sed -n 1p)" || die "the delivery of $QS_BR_MAINLINE could not be resolved (see above); nothing was changed"
		fi
		[ "$out" != pr ] ||
			die "with branches.flow = squash and delivery pr, the target cannot be one of the combined versions ($target): choose another number; nothing was changed"
	done
	if exists_branch "$REL_RELEASE"; then
		case " ${chosen[*]} " in *" $REL_RELEASE "*) ;; *) die "'$REL_RELEASE' exists and is not among the chosen ones" ;; esac
	fi
	taken "$target/$QS_BR_LEAF" && die "'$target/$QS_BR_LEAF' exists: that tree is not released yet"
	# the joined branches are renamed at the end: none may be checked out in another worktree
	here="$(git rev-parse --show-toplevel)"
	while IFS=$'\t' read -r wt b; do
		case " ${chosen[*]} " in *" ${b#refs/heads/} "*) die "'${b#refs/heads/}' is checked out in another worktree ($wt): switch it or remove that worktree; nothing was changed" ;; esac
	done < <(git worktree list --porcelain | awk -v h="$here" '/^worktree /{w=substr($0,10)} /^branch /{ if (w != h) print w "\t" $2 }')
	mkdir -p "$CB_GD"

	# 1. every RELEASE up to date with develop: a temporary merge commit when it is not
	for r in "${chosen[@]}"; do
		t="${tip[$r]}"
		orig[$r]="$(combine_originals "$t")"
		git merge-base --is-ancestor "$CB_BASE" "$t" ||
			echo "[rama] WARN: $r lacks $(behind_count "$t" "$QS_BR_MAINLINE" "$CB_BASE") commit(s) of $QS_BR_MAINLINE: merging $QS_BR_MAINLINE into a temporary commit (no branch moves)" >&2
		if combine_up_to_date "$t"; then
			up[$r]="$CB_OUT"
		else
			bad=1
			echo "[rama] $r: merging $QS_BR_MAINLINE conflicts in files that are not release files:" >&2
			sed '/^$/d; s/^/    /' <<<"$CB_CONFLICTS" >&2
			echo "  Bring $QS_BR_MAINLINE in by hand: git checkout $r && git merge $QS_BR_MAINLINE" >&2
		fi
	done
	if [ "$bad" = 1 ]; then
		combine_stale_help
		die "nothing was changed"
	fi
	# 2. creation order (combine_order_key): author dates, so a rebase or a cherry-pick does not
	# change it; a combined RELEASE takes the earliest date of what it squashed
	for r in "${chosen[@]}"; do
		# shellcheck disable=SC2046 # why: "<branch> <sha>" lines, one word each
		okey[$r]="$(combine_order_key "$(branch_version "$r")" "${tip[$r]}" $(printf '%s' "${orig[$r]}"))"
	done
	# why: a version declared with --contenida goes before the one that holds it, even when its tree
	# was created later; after it, it would be squashed a second time and conflict with itself
	mapfile -t ordered < <(for r in "${chosen[@]}"; do
		case ",$held," in *",$(branch_version "$r"),"* | *",$r,"*) c=0 ;; *) c=1 ;; esac
		printf '%s\t%s\t%s\n' "$c" "${okey[$r]}" "$r"
	done | sort -t $'\t' -k1,1n -k2,2n -k3,3n -k4,4 | cut -f4-)
	[ "${#ordered[@]}" -eq "${#chosen[@]}" ] || die "could not order the RELEASE branches by creation"

	# which versions are already inside another one; a declared one needs the proof too
	for c in ${held//,/ }; do
		t=""
		for r in "${chosen[@]}"; do
			if [ "$c" = "$r" ] || [ "$c" = "$(branch_version "$r")" ]; then t="$r"; fi
		done
		[ -n "$t" ] || die "--contenida $c is not among the chosen versions; nothing was changed"
		decl[$t]=1
	done
	for r in "${ordered[@]}"; do
		miss="" best=""
		for c in "${ordered[@]}"; do
			[ "$c" != "$r" ] && [ -z "${covered[$c]:-}" ] || continue
			# shellcheck disable=SC2046 # why: the shas of the "<branch> <sha>" lines
			if combine_holds "${tip[$c]}" "${tip[$r]}" "${decl[$r]:-0}" $(printf '%s' "${orig[$r]}" | cut -d' ' -f2); then
				covered[$r]="$c"
				break
			fi
			if [ -n "$CB_MISSING" ] && { [ -z "$miss" ] || [ "$(grep -c . <<<"$CB_MISSING")" -lt "$(grep -c . <<<"$miss")" ]; }; then
				miss="$CB_MISSING" best="$c"
			fi
		done
		[ -n "${decl[$r]:-}" ] && [ -z "${covered[$r]:-}" ] || continue
		echo "[rama] --contenida $(branch_version "$r"): no chosen version proves it holds all its work." >&2
		if [ -n "$best" ]; then
			echo "  $best lacks these commits of it:" >&2
			sed '/^$/d; s/^/    /' <<<"$miss" >&2
		fi
		die "--contenida refused; nothing was changed"
	done

	# what each remaining RELEASE applies, in order, and where they would conflict
	for r in "${ordered[@]}"; do
		t="${tip[$r]}"
		[ -z "${covered[$r]:-}" ] || continue
		combine_change "$r" "$t" "${up[$r]}" ${sim_tips[@]+"${sim_tips[@]}"}
		btrees[$r]="$CB_BTREE" ntrees[$r]="$CB_NTREE" copies[$r]="$CB_COPY"
		sims+=("$r" "$CB_BTREE" "$CB_NTREE")
		sim_tips+=("$t")
		while read -r b c; do [ -z "$c" ] || sim_tips+=("$c"); done <<<"${orig[$r]}"
	done
	echo "Combine into $REL_RELEASE, on $QS_BR_MAINLINE ($(git rev-parse --short "$CB_BASE")), oldest first; one squash commit"
	echo "per RELEASE with its own changes; their version/changelog/readme commits are written again for $target:"
	for r in "${ordered[@]}"; do
		echo "  $r$([ -n "${orig[$r]}" ] && echo "  (combined from: $(cut -d' ' -f1 <<<"${orig[$r]}" | tr '\n' ' '))")$([ -z "${covered[$r]:-}" ] || echo "  (all its work is in ${covered[$r]}: not squashed)")"
		pairs+=("$r" "${tip[$r]}")
	done
	out="$(combine_simulate ${sims[@]+"${sims[@]}"})" || die "the combination could not be simulated; nothing was changed"
	if [ -n "$out" ]; then
		echo "Conflicts to solve on the way (the run stops at each one and continues when run again):"
		printf '%s\n' "$out"
	fi
	echo "Then, when every commit is made (all or nothing):"
	combine_archive_plan "${pairs[@]}"
	confirm "Go on (local and origin changes above)?" || die "cancelled; nothing was changed"

	# 3.-6. one squash per RELEASE, in a temporary worktree detached at develop
	CB_WT="$CB_GD/combine-wt"
	plan="$({
		echo "$CB_BASE $target ${QS_BR_FLOW:-merge}"
		for r in "${ordered[@]}"; do echo "$r ${tip[$r]} ${covered[$r]:-}"; done
	} | git hash-object --stdin)"
	if [ -f "$CB_STATE" ]; then
		if [ ! -e "$CB_WT/.git" ]; then
			say "the folder of the stopped run is gone: starting again"
		elif [ "$(combine_state_get plan)" = "$plan" ]; then
			state=1
		elif combine_touched; then
			die "a stopped git combinar of another plan holds your work in $CB_WT: run that command again, or git combinar --abortar to drop it; nothing was changed"
		else say "the stopped run had another plan and nothing was solved in it: starting again"; fi
	fi
	if [ "$state" = 1 ]; then
		while read -r r h; do done_heads[$r]="$h"; done < <(combine_state_get "done")
		stopped="$(combine_state_get stop)"
	else
		rm -f "$CB_STATE"
		rm -rf "$CB_WT"
		git worktree prune
		git worktree add -q --detach "$CB_WT" "$CB_BASE" >/dev/null 2>&1 || die "could not create a temporary worktree; nothing was changed"
	fi
	head="$CB_BASE"
	for r in "${ordered[@]}"; do
		t="${tip[$r]}"
		# why: squashing a RELEASE another one already holds would apply it twice and conflict
		if [ -n "${covered[$r]:-}" ]; then
			say "$r: already contained in ${covered[$r]}; not squashed again"
			done_tips+=("$t")
			if [ -n "${orig[$r]}" ]; then
				while read -r b c; do
					done_tips+=("$c")
					links+=("$c")
				done <<<"${orig[$r]}"
			fi
			links+=("$t")
			CB_UNION+=("$(branch_version "$r")"$'\t'"$t")
			continue
		fi
		[ -z "${copies[$r]}" ] || say "$r: copied from an earlier tree at $(git rev-parse --short "${copies[$r]}"); only what it added since is squashed"
		ntree="${ntrees[$r]}"
		combine_counts "$t" ${done_tips[@]+"${done_tips[@]}"}
		if [ -n "${orig[$r]}" ]; then
			sq="Squashes: ${orig[$r]//$'\n'/$'\n'Squashes: }"$'\n'"Squashes: $r $t"
		else sq="Squashes: $r $t"; fi
		made=0
		tree=""
		if [ -n "${done_heads[$r]:-}" ]; then
			[ "${done_heads[$r]}" = "$head" ] || made=1
			head="${done_heads[$r]}"
		elif [ "$stopped" = "$r" ]; then
			combine_resolved "$r"
			tree="$(git -C "$CB_WT" write-tree)"
		elif [ "$ntree" != "${btrees[$r]}" ]; then
			git -C "$CB_WT" reset -q --hard "$head"
			git -C "$CB_WT" clean -q -fd
			p="$(git commit-tree "${btrees[$r]}" -m "git combinar: base of $r (temporary)")"
			s="$(git commit-tree "$ntree" -p "$p" -m "git combinar: $r (temporary)")"
			if ! git -C "$CB_WT" cherry-pick --no-commit "$s" >"$CB_GD/combine.log" 2>&1; then
				mapfile -t files < <(git -C "$CB_WT" -c core.quotePath=false diff --name-only --diff-filter=U)
				if [ "${#files[@]}" -gt 0 ]; then
					{
						echo "plan $plan"
						for b in "${!done_heads[@]}"; do echo "done $b ${done_heads[$b]}"; done
						[ -z "$(combine_state_get solved)" ] || echo "solved 1"
						echo "stop $r"
						for f in "${files[@]}"; do
							d="-"
							[ ! -e "$CB_WT/$f" ] || d="$(git -C "$CB_WT" hash-object -- "$f")"
							echo "file $d $f"
						done
					} >"$CB_STATE.new"
					mv "$CB_STATE.new" "$CB_STATE"
					combine_stop_print "$r" "${files[@]}"
					die "stopped on a conflict between RELEASE branches"
				fi
				if ! git -C "$CB_WT" diff --cached --quiet; then
					cat "$CB_GD/combine.log" >&2
					die "$r could not be applied; nothing was changed"
				fi
			fi
			tree="$(git -C "$CB_WT" write-tree)"
		fi
		if [ -n "$tree" ] && [ "$tree" != "$(git rev-parse "$head^{tree}")" ]; then
			CB_FILES=""
			# why: with flow = squash every commit carries its Files: block, the squashes too
			[ "${QS_BR_FLOW:-merge}" != squash ] || CB_FILES="$(squash_files_block "$head" "$tree")"
			combine_message "$(branch_version "$r")" "$t" "$sq" ${done_tips[@]+"${done_tips[@]}"} >"$CB_GD/combine.msg"
			# why: the squash keeps the creation date of what it squashes (the order of a later combinar)
			head="$(GIT_AUTHOR_DATE="${okey[$r]%%$'\t'*} +0000" git commit-tree "$tree" -p "$head" -F "$CB_GD/combine.msg")"
			made=1
		fi
		done_heads[$r]="$head"
		# why: once a run has stopped, each step is recorded so that the next run goes on from it
		if [ "$state" = 1 ]; then
			{
				echo "plan $plan"
				for b in "${!done_heads[@]}"; do echo "done $b ${done_heads[$b]}"; done
				if [ "$stopped" = "$r" ] || [ -n "$(combine_state_get solved)" ]; then echo "solved 1"; fi
				if [ -n "$stopped" ] && [ "$stopped" != "$r" ] && [ -z "${done_heads[$stopped]:-}" ]; then
					echo "stop $stopped"
					combine_state_get file | sed 's/^/file /'
				fi
			} >"$CB_STATE.new"
			mv "$CB_STATE.new" "$CB_STATE"
		fi
		say "$r: $CB_N own commit(s) squashed; dropped $CB_M mainline merge(s), $CB_K release commit(s), $CB_J already combined$([ "$made" = 1 ] || echo "; nothing new, no squash commit")"
		done_tips+=("$t")
		if [ -n "${orig[$r]}" ]; then
			while read -r b c; do
				done_tips+=("$c")
				links+=("$c")
			done <<<"${orig[$r]}"
		fi
		links+=("$t")
		CB_UNION+=("$(branch_version "$r")"$'\t'"$t")
	done
	git -C "$CB_WT" reset -q --hard "$head"
	git -C "$CB_WT" clean -q -fd
	# why: the hooks of the release commits read the git-ignored rules of this work tree
	if [ -f "$here/.quality-rules.json" ]; then cp "$here/.quality-rules.json" "$CB_WT/"; fi
	# 7. the changelog reads the original histories: a chain of temporary merges on develop
	m="$CB_BASE"
	for c in "${links[@]}"; do
		m="$(git commit-tree "$c^{tree}" -p "$m" -p "$c" -m "Combine $(git rev-parse --short "$c") (git combinar, temporary)")"
	done
	# 8. the release commits of the new version, still in the temporary worktree (no branch moved)
	REL_VERSION="$target" REL_TIP="$m" REL_CL_BASE="$CB_BASE" REL_PUSH=1
	REL_TAG="$(render_tag "$target/$QS_BR_LEAF")"
	REL_AGAIN="nothing was changed; fix it and run git combinar again"
	# why: no subshell, so errexit still applies inside; every die there says nothing was changed,
	# and combine_cleanup goes back to CB_PWD
	cd "$CB_WT"
	# why: flow = squash: the entry is the union of the reviewed sections of the combined RELEASEs
	[ "${QS_BR_FLOW:-merge}" != squash ] || REL_UNION=combine
	release_commits
	REL_UNION=0
	cd "$here"
	res="$(git -C "$CB_WT" rev-parse HEAD)"
	# 9. the local branches in one transaction: REL_RELEASE on the result, the joined RELEASE
	# branches renamed (kept, so their history stays reachable); HEAD on REL_RELEASE
	combine_apply "$res"
	rm -f "$CB_STATE"
	git worktree remove --force "$CB_WT" >/dev/null 2>&1 || rm -rf "$CB_WT"
	CB_WT=""
	[ -z "$CB_DROPTAG" ] || git tag -d "$CB_DROPTAG" >/dev/null
	git config "qs.release.$target.tag" "$REL_TAG"
	for r in "${chosen[@]}"; do
		[ "$r" = "$REL_RELEASE" ] || git config --unset "qs.release.$(branch_version "$r").tag" 2>/dev/null || true
		# why: a stopped git publicar of a combined RELEASE left its origin tip; that RELEASE is gone
		git config --unset-all "qs.publish.$(branch_version "$r").from" 2>/dev/null || true
	done
	git config --unset-all "qs.publish.$target.from" 2>/dev/null || true
	for c in "${CB_ARCHIVE[@]}"; do say "${c%%$'\t'*} kept as $(cut -f2 <<<"$c")"; done
	# 10. origin last, in one atomic push
	combine_push
	combine_finish
	say "combined ${#chosen[@]} release(s) into $REL_RELEASE; RELEASE branches now: $(release_branches | tr '\n' ' ')"
	echo "Review $QS_BR_CHANGELOG on $REL_RELEASE, then: git publicar --version $target"
}
