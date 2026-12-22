#!/usr/bin/env bash
# flow-check-lib.sh - shared helpers of the CI flow checks (scripts/flow-check/<check>.sh).
# Source it; it defines functions only and changes no shell option.
#   QS_CI_FORMAT   "github" prints findings as GitHub workflow annotations; anything else plain
#   FC_FINDINGS    number of findings printed so far (read it, do not set it)
FC_FINDINGS=0

# fc_range BEFORE AFTER [REMOTE]: print the revision arguments that select the new commits of a push.
# Arguments: $1 the old tip (empty or all zeros for a new ref), $2 the new tip, $3 the remote
# name (default origin), used to exclude commits the remote already has for a new ref.
# Return value: 0 and the arguments on stdout, 1 when AFTER is empty.
fc_range() {
	local before="${1:-}" after="${2:-}" remote="${3:-origin}"
	[ -n "$after" ] || return 1
	if [ -n "${before//0/}" ]; then
		printf '%s..%s\n' "$before" "$after"
	else
		printf '%s --not --remotes=%s\n' "$after" "$remote"
	fi
}

# fc_commits BEFORE AFTER [REMOTE]: list the new commits of a push, oldest first.
# Arguments: as fc_range. Return value: 0 and one sha per line on stdout; 1 when the range
# cannot be built or git fails (for example an unknown object).
fc_commits() {
	local range
	range="$(fc_range "$@")" || return 1
	# shellcheck disable=SC2086 # why: the range is one or more words by design
	git rev-list --reverse $range
}

# fc_finding CHECK REF MESSAGE [HINT]: report one finding and count it.
# Arguments: $1 the check name, $2 the ref or commit it is about, $3 what is wrong, $4 how to
# fix it (optional). Output: "<check>: <ref>: <message>; fix: <hint>" on stdout, or with
# QS_CI_FORMAT=github a "::error title=<check>::..." annotation line (%, CR and LF escaped).
# Return value: 0.
fc_finding() {
	local check="$1" ref="$2" msg="$3" hint="${4:-}" line
	line="${ref}: ${msg}"
	[ -n "$hint" ] && line="${line}; fix: ${hint}"
	FC_FINDINGS=$((FC_FINDINGS + 1))
	if [ "${QS_CI_FORMAT:-}" = github ]; then
		line="${line//'%'/%25}"
		line="${line//$'\r'/%0D}"
		line="${line//$'\n'/%0A}"
		printf '::error title=%s::%s\n' "$check" "$line"
	else
		printf '%s: %s\n' "$check" "$line"
	fi
}

# fc_notice CHECK SUBJECT TEXT: report one notice; unlike fc_finding it is not counted.
# Arguments: $1 the check name, $2 the ref or commit it is about, $3 what is noteworthy.
# Output: "notice: <check>: <subject>: <text>" on stdout, or with QS_CI_FORMAT=github a
# "::notice title=<check>::..." line (%, CR and LF escaped). Return value: 0.
fc_notice() {
	local check="$1" subject="$2" text="$3" line
	line="${subject}: ${text}"
	if [ "${QS_CI_FORMAT:-}" = github ]; then
		line="${line//'%'/%25}"
		line="${line//$'\r'/%0D}"
		line="${line//$'\n'/%0A}"
		printf '::notice title=%s::%s\n' "$check" "$line"
	else
		printf 'notice: %s: %s\n' "$check" "$line"
	fi
}

# fc_weekly: tell whether this is the weekly full-history run.
# Return value: 0 when QS_FC_WEEKLY is set and not 0, 1 otherwise.
fc_weekly() {
	[ -n "${QS_FC_WEEKLY:-}" ] && [ "${QS_FC_WEEKLY}" != 0 ]
}

# fc_status: tell whether any finding was reported.
# Return value: 0 when none, 1 when at least one.
fc_status() {
	[ "$FC_FINDINGS" -eq 0 ]
}
