#!/usr/bin/env bash
# Case ci_history_leak: HC3, the history check reports TESTING commits that leak into a branch.
# Standalone: bash tests/hooks/cases/ci_history_leak.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_history_leak
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_isolate
case_history_fixture

base="$(git rev-parse HEAD)"
tree="$(git rev-parse 'HEAD^{tree}')"
git checkout -q -b 1.0.0/100/feat
clean="$(git commit-tree "$tree" -p "$base" -m "feat: clean")"
run_check 1.0.0/100/feat "$base" "$clean"
[ "$RC" = 0 ] && [ -z "$OUT" ] && ok "HC3: a clean range is not reported" || fail "clean rc=$RC out=$OUT"

# a TESTING marker commit (trailers Sources: and Testing-Create:) inside the pushed range
msg="$(printf 'chore(testing): create\n\nSources:\n1.0.0/ORIGINAL %s\n\nTesting-Create: 1.0.0/ORIGINAL %s\n' "$base" "$base")"
mark="$(git commit-tree "$tree" -p "$clean" -m "$msg")"
run_check 1.0.0/100/feat "$base" "$mark"
[ "$RC" = 1 ] && grep -q "contains TESTING commit ${mark:0:10}" <<<"$OUT" &&
	ok "HC3: a TESTING commit leaking into a branch is reported" || fail "leak rc=$RC out=$OUT"
