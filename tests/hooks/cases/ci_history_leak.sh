#!/usr/bin/env bash
# Case ci_history_leak: HC3, the history check reports TESTING commits that leak into a branch.
# Standalone: bash tests/hooks/cases/ci_history_leak.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() {
	echo "FAIL: ci_history_leak: $*" >&2
	exit 1
}
ok() { echo "ok   ci_history_leak: $*"; }

CLI="$SUITE/scripts/ci-flow-check.sh"
export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"
unset QUALITY_SUITE_DIR QS_POLICY_LOADED

# run_check REF BEFORE AFTER: run the history check in the fixture; sets OUT and RC.
run_check() {
	OUT="$(bash "$CLI" history --ref "$1" --before "$2" --after "$3" 2>&1)" && RC=0 || RC=$?
}

git init -q -b develop "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m "chore: root"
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
