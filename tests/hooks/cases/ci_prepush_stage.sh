#!/usr/bin/env bash
# Case ci_prepush_stage: the generic pre-push stage of the flow checks (NC1). Every
# scripts/flow-check/<check>.sh may define fc_<check>_local REF OLD NEW; a finding refuses the push.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

V=9.7.0 OT=100 RF=RF1
case_fresh_tree "$V" "$OT" "$RF"
FC="$SUITE/scripts/flow-check"
mkdir -p "$FC"
trap 'rm -f "$FC/dummystage.sh"; rmdir "$FC" 2>/dev/null || true' EXIT

# no check file: the push passes
git nr b >/dev/null || fail "nr b"
case_commit b.py "B = 1" "feat: add b"
git push -q origin "$V/$OT/$RF/b" 2>/dev/null && ok "NC1: no check files, the push passes" || fail "push without checks"

# a dummy check that refuses refs ending in "bad"
cat >"$FC/dummystage.sh" <<'DUMMY'
# fc_dummystage_local REF OLD NEW: report a finding when the full REF refs/heads/... ends with "bad".
fc_dummystage_local() {
	case "$1" in refs/heads/*bad) fc_finding dummystage "$1" "bad ref" "rename it" ;; esac
}
DUMMY
git push -q origin "$V/$OT/$RF/b:refs/heads/$V/$OT/$RF/bad" 2>/dev/null &&
	fail "the dummy check did not refuse" || ok "NC1: a finding of fc_<check>_local refuses the push"
case_commit b2.py "B2 = 1" "feat: more b"
git push -q origin "$V/$OT/$RF/b" 2>/dev/null && ok "NC1: a clean ref passes with a check loaded" || fail "clean push refused"
