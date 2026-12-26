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
	fc_unlinked $range
}

# fc_unlinked REVISION...: git rev-list --reverse without the commits that a link commit brings in
# (the link itself stays): they were judged when their version was pushed.
# Arguments: the revision arguments. Output: one sha per line. Return value: 0; 1 when git fails.
fc_unlinked() {
	local all c skip=""
	all="$(git rev-list --reverse "$@")" || return 1
	[ -n "$all" ] || return 0
	while read -r c; do
		if [ -n "$c" ] && fc_is_link "$c"; then skip="$skip$(git rev-list "$c" "^$c^1" | grep -vx "$c" || true)"$'\n'; fi
	done < <(git rev-list --merges "$@")
	if [ -z "$skip" ]; then printf '%s\n' "$all"; else grep -vxF -f <(grep . <<<"$skip") <<<"$all" || true; fi
}

# fc_release_regex: the regex of a release tag name (fc_tags_regex of flow-check/tags.sh).
# Arguments: none. Output: the anchored regex. Return value: 0.
fc_release_regex() {
	# shellcheck source=scripts/flow-check/tags.sh
	declare -F fc_tags_regex >/dev/null || . "$(dirname "${BASH_SOURCE[0]}")/flow-check/tags.sh"
	fc_tags_regex
}

# fc_is_link COMMIT: tell whether COMMIT only joins tagged versions to a line: several parents, the
# tree of the first one, and an annotated release tag on every other one.
# Arguments: $1 the commit. Return value: 0 when it is a link commit, 1 otherwise.
fc_is_link() {
	local c="$1" p rx ps=()
	read -r -a ps < <(git rev-list --no-walk --parents "$c" 2>/dev/null) || return 1
	[ "${#ps[@]}" -gt 2 ] || return 1
	[ "$(git rev-parse "$c^{tree}")" = "$(git rev-parse "$c^1^{tree}")" ] || return 1
	rx="$(fc_release_regex)"
	for p in "${ps[@]:2}"; do
		git for-each-ref --points-at "$p" --format='%(objecttype) %(refname:strip=2)' refs/tags |
			sed -n 's/^tag //p' | grep -E "$rx" >/dev/null || return 1
	done
	return 0
}

# fc_link_base COMMIT: the commit under the link commits on top of a line (COMMIT when it is none).
# Arguments: $1 the commit. Output: a commit id. Return value: 0.
fc_link_base() {
	local c
	c="$(git rev-parse "$1^{commit}")"
	while fc_is_link "$c"; do c="$(git rev-parse "$c^1")"; done
	printf '%s\n' "$c"
}

# fc_link_top COMMIT LINE: the last of the link commits that sit right on top of COMMIT in the
# first-parent history of LINE (COMMIT when there is none).
# Arguments: $1 a commit of that history, $2 the tip of the line. Output: a commit id. Return value: 0.
fc_link_top() {
	local top c
	top="$(git rev-parse "$1^{commit}")"
	while IFS= read -r c; do
		if [ -z "$c" ] || ! fc_is_link "$c"; then break; fi
		top="$c"
	done < <(git rev-list --first-parent --reverse "$1..$2")
	printf '%s\n' "$top"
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
