#!/usr/bin/env bash
# Case ci_history: scripts/flow-check/history.sh through scripts/ci-flow-check.sh.
# Standalone: bash tests/hooks/cases/ci_history.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_history
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_isolate
case_history_fixture

O=1.0.0/100/ORIGINAL
git checkout -q -b 1.0.0/ORIGINAL
git checkout -q -b "$O"
base="$(git rev-parse HEAD)"

# a clean single-parent integration
git checkout -q -b 1.0.0/100/a
git commit -q --allow-empty -m "feat: a"
git checkout -q "$O"
git commit -q --allow-empty -m "feat(a): add a" -m "Refs: 1.0.0/100/a -> $O" -m "Squashed: 1.0.0/100/a $(git rev-parse 1.0.0/100/a)"
ok1="$(git rev-parse HEAD)"
run_check "$O" "$base" "$ok1"
[ "$RC" = 0 ] && [ -z "$OUT" ] && ok "HC1/HC2: a normal squash is clean" || fail "clean squash rc=$RC out=$OUT"

# HC1: a child merged into the ORIGINAL
git checkout -q -b 1.0.0/100/m "$ok1"
git commit -q --allow-empty -m "feat: m"
git checkout -q "$O"
git merge -q --no-ff -m "Merge m" 1.0.0/100/m
mg="$(git rev-parse HEAD)"
run_check "$O" "$ok1" "$mg"
[ "$RC" = 1 ] && grep -q "gets a merge commit (${mg:0:10}) that integrates a branch: under flow squash it needs one single-parent commit from git integra" <<<"$OUT" &&
	ok "HC1: a child merge on an ORIGINAL is reported with the pre-push text" || fail "merge rc=$RC out=$OUT"

# HC2: squashes naming forbidden kinds
git checkout -q -b tmp "$ok1"
for n in 1.0.0/TESTING 1.0.0/100/REVIEW-a 1.0.0/100/ATTEMPT-1 2.0.0/SPIKE 1.0.0/100/CHECKPOINT-a 1.0.0/100/QUARANTINE-q; do
	git commit -q --allow-empty -m "feat(x): squash" -m "Squashed: $n $base"
	run_check "$O" "$ok1" "$(git rev-parse HEAD)"
	[ "$RC" = 1 ] && grep -q "squashes '$n'" <<<"$OUT" && ok "HC2: squash naming $n reported" || fail "squash $n rc=$RC out=$OUT"
	git reset -q --hard "$ok1"
done
git commit -q --allow-empty -m "feat(x): squash" -m "Squashed: 1.0.0/100/ATTEMPT-2 $base" -m "Chosen-from: ATTEMPT-2"
run_check "$O" "$ok1" "$(git rev-parse HEAD)"
[ "$RC" = 0 ] && ok "HC2: a chosen attempt is not reported" || fail "chosen attempt rc=$RC out=$OUT"
git reset -q --hard "$ok1"
git commit -q --allow-empty -m "feat(x): squash" -m "Squashed: 1.0.0/100/SPIKE-s $base"
run_check "$O" "$ok1" "$(git rev-parse HEAD)"
[ "$RC" = 0 ] && ok "HC2: a SPIKE inside the subtree is not reported" || fail "spike inside rc=$RC out=$OUT"
git reset -q --hard "$ok1"

# HC6: a non fast-forward update of a shared ref
git checkout -q -b "$O-alt" "$base"
git commit -q --allow-empty -m "feat: other"
run_check "$O" "$ok1" "$(git rev-parse HEAD)"
[ "$RC" = 1 ] && grep -q "rewrites its history" <<<"$OUT" && ok "HC6: forced push on an ORIGINAL reported" || fail "force rc=$RC out=$OUT"
run_check "feature/x" "$ok1" "$(git rev-parse HEAD)"
[ "$RC" = 0 ] && ok "HC6: a non shared ref is not checked" || fail "final ref rc=$RC out=$OUT"
