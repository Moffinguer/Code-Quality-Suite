#!/usr/bin/env bash
# tags-main.sh - part "main" of the flow check "tags": main only moves fast-forward to a
# release-tagged commit on develop's first-parent line (G2). With branches.delivery resolving
# to pr, the target commit must also belong to a pull request into main (read through gh).
# Sourced by scripts/ci-flow-check.sh (fc_tags_main) and by the pre-push stage (fc_tags_main_local).
# Needs scripts/flow-check-lib.sh and scripts/flow-check/tags.sh (fc_tags_regex).
# Settings: QS_BR_MAIN (from branches.main, default main), QS_BR_MAINLINE (default develop),
# QS_BR_DELIVERY, QS_BR_ENFORCE=off (skips the check).
# why: the helpers are sourced by path computed at run time
# shellcheck disable=SC1091
FC_TAGS_MAIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# fc_tags_main_mode MAIN: resolve branches.delivery for the main branch.
# Arguments: $1 the branch. Output: "pr" or "push" (empty when resolution was refused).
# Return value: 0.
fc_tags_main_mode() {
	(
		declare -F qs_say >/dev/null || . "$FC_TAGS_MAIN_DIR/qs-common.sh"
		. "$FC_TAGS_MAIN_DIR/forge/delivery.sh"
		qs_delivery_resolve "$1" 2>/dev/null | sed -n 1p
	) || true
}

# fc_tags_main_pr SHA REMOTE: tell whether the commit belongs to a pull request into main.
# Arguments: $1 commit sha, $2 remote name. Output: nothing. Return value: 0 a PR into main
# lists the commit; 1 the API answered and none does; 2 no API (provider, gh, login or answer).
fc_tags_main_pr() {
	local sha="$1" remote="${2:-origin}" main="${QS_BR_MAIN:-main}" out py
	declare -F qs_python >/dev/null || . "$FC_TAGS_MAIN_DIR/qs-common.sh"
	. "$FC_TAGS_MAIN_DIR/forge/delivery.sh"
	forge_load "$remote" || return 2
	forge_logged_in || return 2
	out="$(forge_gh api "repos/$QS_FORGE_REPO/commits/$sha/pulls" 2>/dev/null)" || return 2
	py="$(qs_python)" || return 2
	printf '%s' "$out" | "$py" -I -c '
import json, sys
try:
    prs = json.load(sys.stdin)
except ValueError:
    sys.exit(2)
sys.exit(0 if any((p.get("base") or {}).get("ref") == sys.argv[1] for p in prs) else 1)' "$main"
}

# fc_tags_main_check REF OLD NEW REMOTE PREFER: judge one push of main (G2).
# Arguments: $1 full ref, $2 old tip, $3 new tip, $4 remote, $5 "heads" or "remotes": where the
# develop line is looked up first (the other copy wins when it is newer and contains it). Output: findings through fc_finding, notices on stdout.
# Return value: 0.
fc_tags_main_check() {
	local ref="$1" old="${2:-}" new="${3:-}" remote="${4:-origin}" prefer="${5:-heads}"
	local main="${QS_BR_MAIN:-main}" line="${QS_BR_MAINLINE:-develop}" dev="" c mode rc
	local cands=("refs/heads/$line" "refs/remotes/$remote/$line")
	[ "$ref" = "refs/heads/$main" ] || return 0
	[ "${QS_BR_ENFORCE:-block}" != off ] || return 0
	[ -n "${new//0/}" ] || return 0 # why: a deletion is not judged here
	[ "$prefer" = heads ] || cands=("${cands[1]}" "${cands[0]}")
	for c in "${cands[@]}"; do
		if git rev-parse -q --verify "$c^{commit}" >/dev/null 2>&1; then
			dev="$c"
			break
		fi
	done
	# why: a stale copy must not hide a release already on the other one (local develop stays behind
	# origin after git publicar --completar): when one contains the other, judge with the newer
	for c in "${cands[@]}"; do
		[ -n "$dev" ] && [ "$c" != "$dev" ] || continue
		if git rev-parse -q --verify "$c^{commit}" >/dev/null 2>&1 &&
			git merge-base --is-ancestor "$dev" "$c" 2>/dev/null; then
			dev="$c"
		fi
	done
	if [ -z "$dev" ]; then # why: G2 only governs repos that have the mainline branch
		fc_notice tags "$ref" "$line exists neither here nor on $remote; G2 not applied"
		return 0
	fi
	if [ -n "${old//0/}" ]; then
		git merge-base --is-ancestor "$old" "$new" 2>/dev/null ||
			fc_finding tags "$ref" "$main would not fast-forward to ${new:0:9}" \
				"merge the release into $main with a fast-forward only"
	fi
	declare -F fc_tags_regex >/dev/null || . "$FC_TAGS_MAIN_DIR/flow-check/tags.sh"
	if ! git tag --points-at "$new" 2>/dev/null | grep -v '^ot/' | grep -E "$(fc_tags_regex)" >/dev/null; then
		fc_finding tags "$ref" "${new:0:9} carries no release tag" \
			"tag the release on $line first (git release / git publicar), then move $main"
	fi
	if ! git rev-list --first-parent "$dev" | grep -x "$new" >/dev/null; then
		fc_finding tags "$ref" "${new:0:9} is not on the first-parent line of $line" \
			"move $main only to a release commit published on $line"
	fi
	mode="$(fc_tags_main_mode "$main")"
	if [ "$mode" != pr ]; then
		[ "${QS_BR_DELIVERY:-auto}" != pr ] ||
			fc_notice tags "$ref" "delivery is pr but no API answers; pull request not checked"
		return 0
	fi
	rc=0
	fc_tags_main_pr "$new" "$remote" || rc=$?
	case "$rc" in
	0) ;;
	1) fc_finding tags "$ref" "${new:0:9} belongs to no pull request into $main" \
		"open a pull request $line -> $main (branches.delivery is pr)" ;;
	*) fc_notice tags "$ref" "no API answer; pull request not checked" ;;
	esac
	return 0
}

# fc_tags_main REF BEFORE AFTER REMOTE: CI entry (develop is read from the remote first).
# Arguments: as ci-flow-check.sh. Return value: 0 (findings are counted by fc_finding).
fc_tags_main() {
	fc_tags_main_check "$1" "${2:-}" "${3:-}" "${4:-origin}" remotes
}

# fc_tags_main_local REF OLD NEW: pre-push entry (develop is read from the local branch first).
# Arguments: $1 full ref pushed, $2 old sha, $3 new sha. Return value: 0.
fc_tags_main_local() {
	fc_tags_main_check "$1" "${2:-}" "${3:-}" origin heads
}
