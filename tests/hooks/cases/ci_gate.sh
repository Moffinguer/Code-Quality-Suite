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

# scope: a base goes to the engine with the object store, so only changed lines are judged
base="$tip"
new="$(git rev-parse HEAD)"
# scoped BASE SCOPE: the last docker run got that base and scope, and the git object store
scoped() {
	grep -q -- "QS_GIT_DIR=/qs-git .*QS_BASE_REV=$1 -e QS_GATE_SCOPE=$2 " "$CALLS"
}
: >"$CALLS"
ci --push refs/heads/9.9.9/1/topic "$base" "$new" >/dev/null || true
scoped "$base" hunks && ok "push: base and hunks" || fail "push scope: $(cat "$CALLS")"

: >"$CALLS"
QS_GATE_SCOPE=full ci --push refs/heads/9.9.9/1/topic "$base" "$new" >/dev/null || true
scoped "$base" full && ok "push: caller's scope wins" || fail "scope override: $(cat "$CALLS")"

: >"$CALLS"
ci "$base" >/dev/null || true
scoped "$base" hunks && ok "base ref: merge base and hunks" || fail "base ref scope: $(cat "$CALLS")"

# why: an empty-tree base has no old version of any file, so the engine judges every line
empty="$(git hash-object -t tree /dev/null)"
git update-ref -d refs/remotes/origin/develop 2>/dev/null || true
: >"$CALLS"
ci --push refs/tags/9.9.9 "$Z" "$new" >/dev/null || true
scoped "$empty" hunks && ok "no base commit: empty tree" || fail "empty tree base: $(cat "$CALLS")"

: >"$CALLS"
ALL=1 ci >/dev/null || true
grep -q ' run$' "$CALLS" && ! grep -qE 'QS_BASE_REV|QS_GATE_SCOPE' "$CALLS" &&
	ok "ALL=1 judges whole files" || fail "ALL=1: $(cat "$CALLS")"
