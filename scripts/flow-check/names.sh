#!/usr/bin/env bash
# names.sh - flow check "names": branch name, final-behind-parent and CHECKPOINT-on-origin.
# Loaded by scripts/ci-flow-check.sh (fc_names) and by the pre-push stage (fc_names_local).
# It calls the functions of git-flow-lib.sh that pre-push already uses; no rule is copied.

# fc_names_load: make the branch-model functions available (loads git-flow-lib.sh once).
# Return value: 0 when valid_branch_name is usable; 1 when the library cannot be found.
fc_names_load() {
	if ! declare -F valid_branch_name >/dev/null 2>&1; then
		local lib="${QUALITY_SUITE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/git-flow-lib.sh"
		[ -f "$lib" ] || return 1
		# shellcheck source=/dev/null
		. "$lib"
	fi
	qs_policy_load
}

# fc_names_check REF AFTER REMOTE [SKIP_PARENT]: report the name findings of one pushed branch.
# Arguments: $1 branch name (refs/heads/ prefix optional), $2 the pushed tip (empty: REF itself),
# $3 the remote name, $4 1 to skip the behind-parent check. Output: findings through fc_finding.
# Return value: 0.
fc_names_check() {
	local b="${1#refs/heads/}" tip="${2:-}" remote="${3:-origin}" skip="${4:-0}" why p ptip
	[ -n "$tip" ] || tip="$b"
	fc_names_load || {
		fc_finding names "$b" "git-flow-lib.sh not found" "reinstall the suite"
		return 0
	}
	if ! why="$(valid_branch_name "$b")"; then
		fc_finding names "$b" "branch name is not valid: $why" "rename the branch to <version>/<ot>/.../<name>"
		return 0
	fi
	case "${b##*/}" in
	CHECKPOINT-*) fc_finding names "$b" "a CHECKPOINT branch is local only and must not be on $remote" "delete it from $remote" ;;
	esac
	if is_parent_branch "$b" || is_mainline "$b" || is_release_branch "$b" || is_ot_release_branch "$b"; then
		return 0
	fi
	[ "$skip" != 1 ] || return 0
	p="$(parent_branch "$b")"
	[ -n "$p" ] || return 0
	if qs_ref_exists "refs/remotes/$remote/$p"; then ptip="refs/remotes/$remote/$p"; else ptip="$(best_ref "$p" || true)"; fi
	[ -n "$ptip" ] || return 0
	if ! git merge-base --is-ancestor "$ptip" "$tip" 2>/dev/null; then
		fc_finding names "$b" "is behind its parent '$p'" "git subir"
	fi
}

# fc_names REF BEFORE AFTER REMOTE: CI entry point of the check (see ci-flow-check.sh).
# Arguments: as the dispatcher. Return value: 0; findings are reported with fc_finding.
fc_names() {
	fc_names_check "$1" "${3:-}" "${4:-origin}"
}

# fc_names_local REF OLD NEW: pre-push entry point; the stage refuses the push on a finding.
# Arguments: $1 local ref, $2 old remote sha, $3 new sha. A deleted ref (all zeros) is skipped.
# QUALITY_SKIP_PARENT_CHECK=1 skips the behind-parent finding, as the pre-push branch check does
# (git integra and git bug-conocido push a final behind its parent on purpose).
# Return value: 0; findings are reported with fc_finding.
fc_names_local() {
	[ -n "${3//0/}" ] || return 0
	case "$1" in refs/heads/*) ;; *) return 0 ;; esac
	[ "${QS_BR_ENFORCE:-block}" != off ] || return 0
	fc_names_check "$1" "$3" origin "${QUALITY_SKIP_PARENT_CHECK:-0}"
}
