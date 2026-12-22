#!/usr/bin/env bash
# Case ci_rules_file: the flow checks read the rules file named by QS_RULES_FILE (flow.yml).
# Standalone: bash tests/hooks/cases/ci_rules_file.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_rules_file
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
export GIT_CONFIG_GLOBAL="$T/gitconfig" QUALITY_SUITE_DIR="$SUITE"
: >"$GIT_CONFIG_GLOBAL"
unset QS_RULES_FILE

# why: as in CI, the clone has neither .quality-rules.json nor a suite image, so no policy.env
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m one

# run BRANCH: run the names check on a branch at HEAD; prints its output (stdout and stderr) and
# returns its exit code.
run() { bash "$SUITE/scripts/ci-flow-check.sh" names --ref "$1" --after "$(git rev-parse HEAD)" 2>&1; }
b=dependabot/github_actions/x
printf '{"branches": {"allow": ["^dependabot/"]}}\n' >"$T/ci-rules.json"

out="$(run "$b")" && fail "allow applied without a rules file: $out" || ok "no rules file: refused"
out="$(QS_RULES_FILE="$T/ci-rules.json" run "$b")" && ok "allow rule of QS_RULES_FILE applied" ||
	fail "QS_RULES_FILE ignored: $out"
out="$(QS_RULES_FILE="$T/ci-rules.json" run other/x)" && fail "bad name accepted: $out" || ok "other names still refused"
printf '{' >"$T/bad.json"
out="$(QS_RULES_FILE="$T/bad.json" run "$b")" && fail "broken rules file allowed: $out" || ok "broken rules file: defaults"
case "$out" in *"rules file not read"*) ok "broken rules file warned" ;; *) fail "no warning: $out" ;; esac
