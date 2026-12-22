#!/usr/bin/env bash
# tags-refs.sh - part "refs" of the flow check "tags": hidden refs and protected branches (TC3, TC6, G7).
# Sourced by scripts/ci-flow-check.sh (fc_tags_refs) and by the pre-push stage (fc_tags_refs_local).
# Needs scripts/flow-check-lib.sh (fc_finding). Do not edit tags.sh from here.

# fc_tags_refs_is_release BRANCH: tell whether a branch is a RELEASE branch (it replaces its ORIGINAL).
# Arguments: $1 branch name. Return value: 0 when it is <v>/RELEASE or <v>/<ot>/RELEASE (the
# git-flow-lib predicates when loaded, else the leaf name branches.release_leaf), 1 otherwise.
fc_tags_refs_is_release() {
	if declare -F is_release_branch >/dev/null; then
		is_release_branch "$1" && return 0
		is_ot_release_branch "$1" && return 0
	fi
	[ "${1##*/}" = "${QS_BR_RELEASE_LEAF:-RELEASE}" ]
}

# fc_tags_refs_judge REF OLD NEW REMOTE: report what a ref update breaks.
# Arguments: $1 full ref, $2 old sha (empty or zeros: new ref), $3 new sha (empty or zeros: delete),
# $4 remote name (default origin), used to find the child branches of an ORIGINAL.
# Output: one fc_finding per problem: a push of refs/tags/ot/*; a move or delete of an existing
# refs/ot/<v>/<ot>; a delete of develop or main; a delete of <F>/ORIGINAL that still has child
# branches on the remote (G7, a notice only) that the same push does not delete (FC_PUSH_DELETED, set by the
# pre-push stage: remote refs deleted by this push, one per line). Return value: 0.
fc_tags_refs_judge() {
	local ref="$1" old="${2:-}" new="${3:-}" remote="${4:-origin}" name folder kids
	local had=0 gone=0
	[ -n "${old//0/}" ] && had=1
	[ -n "$new" ] && [ -z "${new//0/}" ] && gone=1 # why: an empty NEW means unknown, only zeros mean delete
	case "$ref" in
	refs/tags/ot/*)
		fc_finding tags "${ref#refs/tags/}" "ot/ tags are not published (the OT marker lives in a hidden ref)" \
			"delete the local tag; git publicar keeps refs/ot/<version>/<ot>"
		;;
	refs/ot/*)
		if [ "$had" = 1 ] && [ "$gone" = 1 ]; then
			fc_finding tags "${ref#refs/}" "hidden ref deleted" "refs/ot/* is immutable: restore it"
		elif [ "$had" = 1 ] && [ "$old" != "$new" ]; then
			fc_finding tags "${ref#refs/}" "hidden ref moved" "refs/ot/* is immutable: push the old value back"
		fi
		;;
	refs/heads/develop | refs/heads/main)
		[ "$gone" = 1 ] && fc_finding tags "${ref#refs/heads/}" "protected branch deleted" \
			"${ref#refs/heads/} is never deleted"
		;;
	refs/heads/*/ORIGINAL)
		name="${ref#refs/heads/}"
		folder="${name%/ORIGINAL}"
		if [ "$gone" = 1 ]; then
			kids="$(git for-each-ref --format='%(refname)' "refs/remotes/$remote/$folder/" 2>/dev/null |
				sed "s|^refs/remotes/$remote/$folder/||" | grep -v '^ORIGINAL$' |
				grep -vxF -f <(printf '%s\n' "${FC_PUSH_DELETED:-}" | sed "s|^refs/heads/$folder/||") |
				while read -r k; do fc_tags_refs_is_release "$folder/$k" || printf '%s\n' "$k"; done |
				head -n 3 | tr '\n' ' ')" || kids=""
			# why: git integra legitimately deletes a child ORIGINAL and leaves its children for git arbol --limpiar
			[ -z "${kids// /}" ] || fc_notice tags "$name" "ORIGINAL deleted while child branches exist on $remote: ${kids}"
		fi
		;;
	esac
	return 0
}

# fc_tags_refs_changelog: report every commit hash CHANGELOG.md cites that no branch or tag reaches.
# Arguments: none (reads CHANGELOG.md of the working tree). Output: one fc_finding per hash.
# Return value: 0.
fc_tags_refs_changelog() {
	local h
	[ -f CHANGELOG.md ] || return 0
	while read -r h; do
		[ -n "$h" ] || continue
		[ -n "$(git for-each-ref --contains "$h" --count=1 refs/heads refs/remotes refs/tags 2>/dev/null)" ] ||
			fc_finding tags "${h:0:10}" "CHANGELOG.md cites a commit no branch or tag reaches" \
				"restore the commit or fix the entry"
	done < <(grep -Eo '/commit/[0-9a-f]{40}' CHANGELOG.md | cut -d/ -f3 | sort -u)
	return 0
}

# fc_tags_refs REF BEFORE AFTER REMOTE: CI entry; judges the event and, on a scheduled run, the CHANGELOG hashes.
# Arguments: as ci-flow-check.sh. The weekly run is fc_weekly (QS_FC_WEEKLY).
# Return value: 0 (findings are counted by fc_finding).
fc_tags_refs() {
	fc_tags_refs_judge "$1" "${2:-}" "${3:-}" "${4:-origin}"
	if fc_weekly; then fc_tags_refs_changelog; fi
	return 0
}

# fc_tags_refs_local REF OLD NEW: pre-push entry; the same judgement on a pushed ref.
# Arguments: $1 full ref, $2 old sha, $3 new sha. Output: findings through fc_finding. Return value: 0.
fc_tags_refs_local() {
	fc_tags_refs_judge "$1" "${2:-}" "${3:-}" origin
}
