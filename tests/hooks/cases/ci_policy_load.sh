#!/usr/bin/env bash
# Case ci_policy_load: every CI flow check obeys the rules file named in QS_RULES_FILE
# (commit.files, commit.forbidden_coauthors, branches.tag, branches.mainline, branches.main).
# A variable already set in the environment still wins over the file.
# Standalone: bash tests/hooks/cases/ci_policy_load.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_policy_load
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

export QUALITY_SUITE_DIR="$SUITE" QS_POLICY_NO_DOCKER=1
unset QS_RULES_FILE QS_COMMIT_FILES QS_COMMIT_FORBIDDEN_COAUTHORS QS_BR_TAG QS_BR_MAINLINE QS_BR_MAIN QS_CI_FORMAT
CLI="$SUITE/scripts/ci-flow-check.sh"

git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m "chore: root" --no-verify
base="$(git rev-parse HEAD)"

# rules JSON: write JSON to the rules file that the next runs read.
rules() {
	printf '%s\n' "$1" >"$T/rules.json"
	export QS_RULES_FILE="$T/rules.json"
}
# run CHECK REF BEFORE: run one check up to HEAD; sets OUT (both streams) and RC.
run() { OUT="$(bash "$CLI" "$1" --ref "$2" --before "$3" --after "$(git rev-parse HEAD)" 2>&1)" && RC=0 || RC=$?; }

echo x >f
git add f
git commit -q --no-verify -m "feat: no files block"
rules '{}'
run messages refs/heads/x "$base"
[ "$RC" = 1 ] && grep -q "Files:" <<<"$OUT" && ok "Files: block required by default" || fail "default rc=$RC out=$OUT"
rules '{"commit": {"files": "off"}}'
run messages refs/heads/x "$base"
[ "$RC" = 0 ] && [ -z "$OUT" ] && ok "commit.files off honoured" || fail "files off rc=$RC out=$OUT"
OUT="$(QS_COMMIT_FILES=block bash "$CLI" messages --ref x --before "$base" --after HEAD 2>&1)" && RC=0 || RC=$?
[ "$RC" = 1 ] && ok "environment wins over the rules file" || fail "env rc=$RC out=$OUT"

prev="$(git rev-parse HEAD)"
git commit -q --no-verify --allow-empty -m "chore: bot" -m "Co-Authored-By: Robo <r@example.org>" -m "$(printf 'Files:\n(none)')"
rules '{"commit": {"forbidden_coauthors": ["Robo"]}}'
OUT="$(QS_PR_FORK=true bash "$CLI" messages --ref x --before "$prev" --after HEAD 2>&1)" && RC=0 || RC=$?
grep -q "forbidden AI co-author or Generated" <<<"$OUT" && ok "fork check reads commit.forbidden_coauthors" ||
	fail "coauthors rc=$RC out=$OUT"

git tag -a rel-1.0.0 -m x
rules '{"branches": {"tag": "rel-{version}"}}'
run tags refs/tags/rel-1.0.0 ""
grep -q "does not match branches.tag" <<<"$OUT" && fail "branches.tag ignored: $OUT"
ok "tags check reads branches.tag"

rules '{"branches": {"mainline": "trunk"}}'
run develop refs/heads/trunk "$base"
[ "$RC" = 1 ] && grep -q "neither a release commit" <<<"$OUT" && ok "develop check reads branches.mainline" ||
	fail "mainline rc=$RC out=$OUT"

git branch trunk "$base"
rules '{"branches": {"mainline": "trunk", "main": "prod"}}'
run tags refs/heads/prod "$base"
[ "$RC" = 1 ] && grep -q "carries no release tag\|not on the first-parent line of trunk" <<<"$OUT" &&
	ok "tags check reads branches.main" || fail "main rc=$RC out=$OUT"
