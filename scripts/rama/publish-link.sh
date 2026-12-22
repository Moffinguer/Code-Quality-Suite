#!/usr/bin/env bash
# rama/publish-link.sh - the link commit of git publicar (module of git-rama.sh): joins to develop
# the release tags it does not reach (the versions git combinar absorbed). Sourced by
# rama/publish.sh; defines functions only.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC1091
. "$DIR/flow-check-lib.sh"

# publish_link_held: what still belongs to an open version, one item per line: the tag of every
# other '<v>/RELEASE' and the RELEASE tips it absorbed ('Squashes:' lines).
# Arguments: none; reads REL_RELEASE. Output: tag names and commit ids. Returns: 0.
publish_link_held() {
	local r
	while IFS= read -r r; do
		[ -n "$r" ] && [ "$r" != "$REL_RELEASE" ] || continue
		combine_absorbed_tag "$(branch_version "$r")"
		echo
		git log --format=%B "$(best_ref "$r")" "^$(best_ref "$QS_BR_MAINLINE")" -- |
			sed -n 's/^Squashes: [^ ]* \([0-9a-f]\{40\}\)[[:space:]]*$/\1/p'
	done < <(release_branches)
	return 0
}

# publish_link_open <commit>: whether an open version (its RELEASE or an ORIGINAL) contains <commit>.
# Arguments: $1 a commit; reads REL_RELEASE. Returns: 0 when one does, 1 otherwise.
publish_link_open() {
	local b
	while IFS= read -r b; do
		b="${b#refs/heads/}"
		b="${b#refs/remotes/origin/}"
		case "$b" in "$REL_RELEASE" | "$QS_BR_ARCHIVE"/* | "$QS_BR_ARCHIVE"-*) continue ;; esac
		if is_release_branch "$b" || is_parent_branch "$b"; then return 0; fi
	done < <(git for-each-ref --contains "$1" --format='%(refname)' refs/heads refs/remotes/origin)
	return 1
}

# publish_link_tags <develop>: the release tags to link: annotated, named after branches.tag, not
# reachable from <develop>, not REL_TAG. One that origin lacks, or that an open version still
# holds, is left out with a note.
# why: linking tells git that the tagged work is in develop, so a rebase or merge of a version that
# still carries it would drop it; and CI can only accept the link by the tags origin has
# Arguments: $1 a develop commit; reads REL_TAG. Output: "<tag> <commit>" lines. Returns: 0.
publish_link_tags() {
	local dev="$1" t obj c rx held remote="" out="" left=""
	rx="$(fc_release_regex)"
	held="$(publish_link_held)"
	! has_origin || remote="$(git ls-remote --tags origin 2>/dev/null || true)"
	while read -r t obj c; do
		[ "$t" != "$REL_TAG" ] && [ -n "$c" ] && [[ $t =~ $rx ]] || continue
		if { has_origin && ! grep -qxF "$obj"$'\t'"refs/tags/$t" <<<"$remote"; } ||
			grep -qxF -e "$t" -e "$c" <<<"$held" || publish_link_open "$c"; then
			left="$left $t"
		else
			out="$out$t $c"$'\n'
		fi
	done < <(git for-each-ref --no-merged "$dev" --sort=v:refname --format='%(refname:strip=2) %(objectname) %(*objectname)' refs/tags)
	[ -z "$left" ] || say "not linked to $QS_BR_MAINLINE (not on origin, or in a version still open):$left" >&2
	printf '%s' "$out"
}

# publish_link_names <lines>: the tags of publish_link_tags as "a, b, c".
# Arguments: $1 the lines. Output: the names. Returns: 0.
publish_link_names() { cut -d' ' -f1 <<<"$1" | paste -sd, - | sed 's/,/, /g'; }

# publish_link_commit <first parent> <lines>: write the link commit: the tree of <first parent>, that
# commit first and then the tagged ones (none that another one contains). No ref moves.
# Arguments: $1 the develop commit; $2 the lines of publish_link_tags. Output: the commit id.
# Returns: 0; not 0 when git fails.
publish_link_commit() {
	local first="$1" list="$2" top c parents=()
	# shellcheck disable=SC2046 # why: one commit id per word
	top="$(git merge-base --independent $(cut -d' ' -f2 <<<"$list"))" || return 1
	while read -r _ c; do
		grep -qx "$c" <<<"$top" || continue
		case " ${parents[*]-} " in *" $c "*) continue ;; esac # why: two tags may share a commit
		parents+=(-p "$c")
	done <<<"$list"
	{
		printf 'chore(history): link tagged versions into develop\n\n'
		printf 'Joins the tagged commits that %s did not reach (%s). No file changes.\n\n' \
			"$QS_BR_MAINLINE" "$(publish_link_names "$list")"
		squash_files_block "$first" "$first"
	} | git commit-tree "$first^{tree}" -p "$first" "${parents[@]}" -F -
}

# publish_link_origin: after a pull request release: link the loose tags on top of origin's develop
# with a push of its own.
# why: the release is already published, so a server that only takes pull requests must not undo it
# Arguments: none. Returns: 0 (a refused push only warns; the next release tries again).
publish_link_origin() {
	local dev list c
	dev="$(git rev-parse -q --verify "refs/remotes/origin/$QS_BR_MAINLINE")" || return 0
	list="$(publish_link_tags "$dev")"
	[ -n "$list" ] || return 0
	if c="$(publish_link_commit "$dev" "$list")" && git push -q origin "$c:refs/heads/$QS_BR_MAINLINE"; then
		say "linked $(publish_link_names "$list") into $QS_BR_MAINLINE: $(git rev-parse --short "$c") (no file changes)"
	else
		say "WARN: $(publish_link_names "$list") could not be linked into $QS_BR_MAINLINE; the release is published and the next one tries again"
	fi
	return 0
}
