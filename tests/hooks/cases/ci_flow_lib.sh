#!/usr/bin/env bash
# Case ci_flow_lib: scripts/flow-check-lib.sh and scripts/ci-flow-check.sh with a dummy check.
# Standalone: bash tests/hooks/cases/ci_flow_lib.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_flow_lib
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
mkdir -p "$T/checks"
cat >"$T/checks/dummy.sh" <<'DUMMY'
# fc_dummy REF BEFORE AFTER REMOTE: report a finding unless REF is "good".
fc_dummy() {
	[ "$1" = good ] && return 0
	fc_finding dummy "$1" "bad ref" "rename it"
}
DUMMY
export QS_FLOW_CHECK_DIR="$T/checks"

out="$(bash "$CLI" dummy --ref good --before "" --after "" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "no finding exits 0" || fail "clean run rc=$rc out=$out"

out="$(bash "$CLI" dummy --ref bad 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && [ "$out" = "dummy: bad: bad ref; fix: rename it" ] && ok "finding exits 1, plain line" ||
	fail "plain finding rc=$rc out=$out"

out="$(QS_CI_FORMAT=github bash "$CLI" dummy --ref bad 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && [ "$out" = "::error title=dummy::bad: bad ref; fix: rename it" ] && ok "github format line" ||
	fail "github finding rc=$rc out=$out"

bash "$CLI" nope --ref x >/dev/null 2>&1 && rc=0 || rc=$?
[ "$rc" = 2 ] && ok "unknown check exits 2" || fail "unknown check rc=$rc"
bash "$CLI" dummy >/dev/null 2>&1 && rc=0 || rc=$?
[ "$rc" = 2 ] && ok "missing --ref exits 2" || fail "missing ref rc=$rc"

# a part file adds its own CI entry fc_<check>_<part>, run after fc_<check>
cat >"$T/checks/dummy-extra.sh" <<'PART'
# fc_dummy_extra REF BEFORE AFTER REMOTE: report a finding when REF is "extra".
fc_dummy_extra() {
	[ "$1" = extra ] || return 0
	fc_finding dummy-extra "$1" "extra ref" "drop it"
}
PART
out="$(bash "$CLI" dummy --ref good 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && ok "part silent on a good ref" || fail "part good rc=$rc out=$out"
out="$(bash "$CLI" dummy --ref extra 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "dummy-extra: extra: extra ref" <<<"$out" && grep -q "dummy: extra: bad ref" <<<"$out" &&
	ok "part CI entry runs after the check" || fail "part entry rc=$rc out=$out"
rm -f "$T/checks/dummy-extra.sh"

# range calculation on a throwaway repo
. "$SUITE/scripts/flow-check-lib.sh"
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
# why: commit-tree runs no hook; the suite installed by earlier cases would judge these commits
empty="$(git hash-object -t tree /dev/null)"
a="$(git commit-tree "$empty" -m "chore: one")" || fail "commit one"
b="$(git commit-tree "$empty" -p "$a" -m "chore: two")" || fail "commit two"
git update-ref refs/heads/main "$b"
[ "$(fc_range "$a" "$b")" = "$a..$b" ] && ok "range of an update" || fail "update range"
[ "$(fc_commits "$a" "$b")" = "$b" ] && ok "commits of an update" || fail "update commits"
z=0000000000000000000000000000000000000000
[ "$(fc_commits "$z" "$b" | wc -l)" -eq 2 ] && ok "new ref lists its commits" || fail "new ref commits"

# fc_notice is uncounted and has a plain and a github form; fc_weekly follows QS_FC_WEEKLY
before_n="$FC_FINDINGS"
[ "$(fc_notice chk sub "some text")" = "notice: chk: sub: some text" ] && [ "$FC_FINDINGS" = "$before_n" ] &&
	[ "$(QS_CI_FORMAT=github fc_notice chk sub "a%b")" = "::notice title=chk::sub: a%25b" ] &&
	ok "fc_notice prints notices without counting" || fail "fc_notice"
{ ! QS_FC_WEEKLY='' fc_weekly && ! QS_FC_WEEKLY=0 fc_weekly && QS_FC_WEEKLY=1 fc_weekly; } &&
	ok "fc_weekly follows QS_FC_WEEKLY" || fail "fc_weekly"
