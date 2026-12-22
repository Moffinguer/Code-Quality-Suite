#!/usr/bin/env bash
# tags-immutable.sh - part "immutable" of the flow check "tags": a tag that exists is never moved
# or deleted (TC4). Sourced by scripts/ci-flow-check.sh (fc_tags_immutable) and by the pre-push
# stage (fc_tags_immutable_local). Needs scripts/flow-check-lib.sh (fc_finding).

# fc_tags_immutable_judge REF OLD NEW: report a tag push that moves or deletes an existing tag.
# Arguments: $1 full ref, $2 old sha (empty or zeros: new ref), $3 new sha (zeros: delete).
# Output: one fc_finding for a refs/tags/* ref that is moved or deleted. Return value: 0.
fc_tags_immutable_judge() {
	local ref="$1" old="${2:-}" new="${3:-}" name
	case "$ref" in refs/tags/*) ;; *) return 0 ;; esac
	[ -n "${old//0/}" ] || return 0 # why: creating a tag is always fine
	name="${ref#refs/tags/}"
	if [ -z "${new//0/}" ]; then
		fc_finding tags "$name" "existing tag deleted" "tags are immutable; cut a new tag instead"
	elif [ "$old" != "$new" ]; then
		fc_finding tags "$name" "existing tag moved from ${old:0:9} to ${new:0:9}" \
			"tags are immutable; cut a new tag instead"
	fi
	return 0
}

# fc_tags_immutable REF BEFORE AFTER REMOTE: CI entry; reports the delete and update events.
# Arguments: as ci-flow-check.sh. Return value: 0 (findings are counted by fc_finding).
fc_tags_immutable() {
	fc_tags_immutable_judge "$1" "${2:-}" "${3:-}"
}

# fc_tags_immutable_local REF OLD NEW: pre-push entry; refuses moving or deleting a pushed tag.
# Arguments: $1 full ref, $2 old sha, $3 new sha. Return value: 0 (the caller reads FC_FINDINGS).
fc_tags_immutable_local() {
	fc_tags_immutable_judge "$1" "${2:-}" "${3:-}"
}
