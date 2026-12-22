#!/usr/bin/env bash
# children_pending ignores children whose special type is never integrated (SPIKE), but still
# counts an ordinary child that is not integrated yet.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
export QS_PUBLISH=0
git np 6.0.0 >/dev/null && git np ot1 >/dev/null || fail "tree"
N=6.0.0/ot1/ORIGINAL
git spike >/dev/null 2>&1 || fail "git spike"
git checkout -q "$N"
[ "$(case_flow_eval children_pending "$N")" = "" ] &&
	ok "a SPIKE child does not count as pending" || fail "SPIKE blocks: $(case_flow_eval children_pending "$N")"
git nr feat >/dev/null || fail "nr feat"
plumb_commit local 6.0.0/ot1/feat a.txt one "feat: add a" >/dev/null
git checkout -q "$N"
[ "$(case_flow_eval children_pending "$N")" = 6.0.0/ot1/feat ] &&
	ok "an ordinary child is still pending" || fail "ordinary child: $(case_flow_eval children_pending "$N")"
