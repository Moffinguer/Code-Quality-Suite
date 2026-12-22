#!/usr/bin/env bash
# Cases of the local-only agent worktree branch names: agent/<version>-<ot>-<final> is valid,
# malformed ones are not, and pre-push refuses pushing agent/* (post-checkout uses the same check).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015,SC2153
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

# valid BRANCH: valid_branch_name must accept it. Arguments: $1 branch. Returns: 0 or fails.
valid() { case_flow_eval "valid_branch_name '$1'" >/dev/null 2>&1 || fail "refused but valid: $1"; }

# invalid BRANCH: valid_branch_name must refuse it. Arguments: $1 branch. Returns: 0 or fails.
invalid() { ! case_flow_eval "valid_branch_name '$1'" >/dev/null 2>&1 || fail "accepted but invalid: $1"; }

valid agent/7.2.0-B3-worktree_names
valid agent/8.0.0-188858-login
invalid agent/worktree-agent-a3aed4ab
invalid agent/7.2.0-B3
invalid agent/x-B3-login
invalid agentx/7.2.0-B3-login
ok "valid_branch_name: agent/<version>-<ot>-<final> is a local class"

git checkout -q -b agent/7.2.0-B3-wn
note="$(bash "$SUITE/hooks/post-checkout" 0 0 1 2>&1 || true)"
! grep -q "does not follow" <<<"$note" && ok "post-checkout: no complaint for agent/*" || fail "post-checkout: $note"

# why: the hook runs through a real push, as special_hooks.sh does
if git push -q origin agent/7.2.0-B3-wn >"$T/o" 2>&1; then fail "agent branch pushed"; fi
grep -q "local agent branch" "$T/o" && ok "pre-push refuses agent/*" || fail "pre-push agent: $(cat "$T/o")"
