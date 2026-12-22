#!/usr/bin/env bash
# messages.sh - CI flow check "messages": every new commit message against the commit-msg rules.
# Sourced by ci-flow-check.sh (after qs-common.sh and flow-check-lib.sh); defines functions only.
# why: one rule, one function. The message rules run through hooks/commit-msg itself, so the
# hook and CI give the same result; only the Files: block is compared here against the diff.

# fc_messages_one SHA: check one commit message and its Files: block.
# Arguments: $1 the commit. Output: one finding per problem through fc_finding.
# Severity hook: when a part file defines fc_messages_external SHA and it returns 0 (the commit
# comes from outside the team, for example a fork or bot PR), the problems are reported as
# notices through fc_notice instead of findings.
# Return value: 0 (findings are reported, not returned).
fc_messages_one() {
	local sha="$1" short msgf out rc line have want parent report=fc_finding
	short="${sha:0:10}"
	if declare -F fc_messages_external >/dev/null && fc_messages_external "$sha"; then report=fc_notice; fi
	msgf="$(mktemp)"
	git log -1 --format=%B "$sha" >"$msgf"
	rc=0
	out="$(env QUALITY_SUITE_DIR="$QUALITY_SUITE_DIR" bash "$QUALITY_SUITE_DIR/hooks/commit-msg" "$msgf" 2>&1)" || rc=$?
	rm -f "$msgf"
	if [ "$rc" -ne 0 ]; then
		while IFS= read -r line; do
			[ -n "$line" ] || continue
			# why: the hook repairs the Files: block of the temp message; the diff check below reports it
			case "$line" in "commit-msg: added the Files:"* | "commit-msg: restored the Files:"*) continue ;; esac
			"$report" messages "$short" "$line" "git commit --amend (rules of commit-msg)"
		done <<<"$out"
	fi
	[ "${QS_COMMIT_FILES:-block}" = off ] && return 0
	have="$(git log -1 --format=%B "$sha" | awk '
		infiles && $0 == "" { exit }
		infiles { print; next }
		$0 == "Files:" { infiles = 1; print }')"
	parent="$(git rev-parse -q --verify "$sha^" 2>/dev/null || qs_empty_tree)"
	want="$(qs_files_block "$parent" "$sha")"
	if [ -z "$have" ]; then
		"$report" messages "$short" "the message has no Files: block" "git commit --amend"
	elif [ "$have" != "$want" ]; then
		"$report" messages "$short" "the Files: block does not match the commit diff" "expected: ${want//$'\n'/ | }"
	fi
	return 0
}

# fc_messages REF BEFORE AFTER [REMOTE]: check every new commit of the push.
# Arguments: REF names a failure; BEFORE, AFTER, REMOTE as fc_commits.
# Return value: 0 (reports through fc_finding); an unreadable range is itself a finding.
fc_messages() {
	local ref="$1" before="${2:-}" after="${3:-}" remote="${4:-origin}" sha commits
	commits="$(fc_commits "$before" "$after" "$remote")" || {
		fc_finding messages "$ref" "cannot list the new commits" "fetch the full history"
		return 0
	}
	# shellcheck source=/dev/null
	. "$QUALITY_SUITE_DIR/scripts/commit-files-lib.sh"
	while IFS= read -r sha; do
		[ -n "$sha" ] || continue
		fc_messages_one "$sha"
	done <<<"$commits"
	return 0
}
