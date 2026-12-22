#!/usr/bin/env bash
# Cases of ci-check.sh --push (GJ2) and the default rules file (GJ3), with the fake docker.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

Z=0000000000000000000000000000000000000000
CALLS="$FAKE_DOCKER_DIR/calls.log"
export QUALITY_SUITE_DIR="$SUITE"

# ci ARGS...: run ci-check.sh and print its output. Returns: its status.
ci() { "$SUITE/scripts/ci-check.sh" "$@" 2>&1; }

# no change: before == after -> nothing new, Docker not called
head="$(git rev-parse HEAD)"
: >"$CALLS"
out="$(ci --push refs/heads/develop "$head" "$head")" || fail "no-change push failed: $out"
case "$out" in *"nothing new"*) ok "nothing new" ;; *) fail "no 'nothing new': $out" ;; esac
[ ! -s "$CALLS" ] && ok "docker not called on no change" || fail "docker called: $(cat "$CALLS")"

# deleted ref: after all zeros -> nothing new
out="$(ci --push refs/heads/gone "$head" "$Z")" || fail "delete failed: $out"
case "$out" in *"nothing new"*) ok "delete: nothing new" ;; *) fail "delete: $out" ;; esac

# new branch off develop: only the branch's own files are listed (merge base with origin/develop)
git checkout -q -b 9.9.9/1/topic
printf 'x\n' >topic.txt
git add topic.txt
git commit -q --no-verify -m "feat: topic"
tip="$(git rev-parse HEAD)"
out="$(ci --push refs/heads/9.9.9/1/topic "$Z" "$tip")" || true
case "$out" in *"verifying 1 file"*) ok "new branch range = merge base" ;; *) fail "new branch range: $out" ;; esac

# rules default: .github/quality-rules.json is mounted when QS_RULES_FILE is unset
mkdir -p .github
printf '{}\n' >.github/quality-rules.json
git add .github/quality-rules.json
git commit -q --no-verify -m "chore: rules"
: >"$CALLS"
ci --push refs/heads/9.9.9/1/topic "$tip" "$(git rev-parse HEAD)" >/dev/null || true
grep -q 'qs-rules.json' "$CALLS" && ok "default rules file" || fail "rules default not used: $(cat "$CALLS")"
