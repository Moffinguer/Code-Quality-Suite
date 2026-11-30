#!/usr/bin/env bash
# develop-pr.sh - part "pr" of flow check "develop": with delivery pr every new commit of the
# mainline must belong to a merged pull request (HC4, pr part). With delivery push or auto
# (resolved to push) nothing is checked. An unreachable API or a missing token/provider is a
# notice, never a finding. Every new commit is asked, bug-row commits (Known-bug: trailer) too.
# Pre-push has no entry: a commit that is not on the remote has no pull request yet.
# Loaded by scripts/ci-flow-check.sh after develop.sh (fc_develop_pr). Needs the forge layer
# (scripts/forge/delivery.sh) and QUALITY_SUITE_DIR. Mainline name: QS_BR_MAINLINE.

# fc_develop_pr_merged SHA: ask the forge whether a merged pull request holds the commit
# (GET repos/<repo>/commits/<sha>/pulls; the forge layer has no such function yet, so it lives
# here). Needs forge_load done (QS_FORGE_REPO, forge_gh). Arguments: $1 commit sha.
# Return value: 0 a merged PR holds it, 1 none, 2 API or parse error or no Python 3 (qs_python
# from scripts/qs-common.sh, sourced by the forge layer).
fc_develop_pr_merged() {
	local out py
	py="$(qs_python)" || return 2
	out="$(forge_gh api "repos/$QS_FORGE_REPO/commits/$1/pulls" 2>/dev/null)" || return 2
	printf '%s' "$out" | "$py" -I -c '
import json, sys
try:
    prs = json.load(sys.stdin)
except ValueError:
    sys.exit(2)
sys.exit(0 if any(p.get("merged_at") for p in prs) else 1)'
}

# fc_develop_pr REF BEFORE AFTER REMOTE: CI entry of the part.
# Arguments: as ci-flow-check.sh. Output: findings through fc_finding, notices on stdout.
# Return value: 0 (findings counted by fc_finding).
fc_develop_pr() {
	local ref="$1" before="$2" after="$3" remote="${4:-origin}" main c short rc res
	declare -F qs_policy_load >/dev/null && qs_policy_load 2>/dev/null
	main="${QS_BR_MAINLINE:-develop}"
	[ "$ref" = "refs/heads/$main" ] || [ "$ref" = "$main" ] || return 0
	[ -n "$after" ] || after="$(git rev-parse -q --verify "refs/heads/$main" 2>/dev/null)" || return 0
	# shellcheck source=scripts/forge/delivery.sh
	. "${QUALITY_SUITE_DIR:?}/scripts/forge/delivery.sh"
	res="$(QS_FORGE_REMOTE="$remote" qs_delivery_resolve "$main" 2>/dev/null)" || {
		fc_notice develop "$main" "delivery could not be resolved (no token, login or provider); pull requests not checked"
		return 0
	}
	[ "$(head -n1 <<<"$res")" = pr ] || return 0
	forge_load "$remote" || return 0
	while IFS= read -r c; do
		[ -n "$c" ] || continue
		short="${c:0:10}"
		rc=0
		fc_develop_pr_merged "$c" || rc=$?
		case "$rc" in
		0) ;;
		1) fc_finding develop "$main" "commit $short has no merged pull request" "delivery is pr: land commits on $main through a pull request" ;;
		*) fc_notice develop "$short" "the pull request of the commit could not be read (API error); not checked" ;;
		esac
	done < <(fc_commits "$before" "$after" "$remote" || true)
	return 0
}
