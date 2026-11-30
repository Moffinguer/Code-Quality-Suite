#!/usr/bin/env bash
# git integra refuses a final whose target ORIGINAL is behind its own parent ORIGINAL on origin
# (7.2.1/flow/integra_stale): nothing changes; an up-to-date target integrates as before.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

V=9.3.0 OT="$V/600"
RF="$OT/RF1"
case_sandbox squash
export QS_PUBLISH=0
git np "$V" >/dev/null && git np 600 >/dev/null && git np RF1 >/dev/null || fail "stale: tree $RF"
git push -q origin "$V/ORIGINAL" "$OT/ORIGINAL" "$RF/ORIGINAL" 2>/dev/null || fail "stale: push ORIGINALs"

# the OT ORIGINAL moves ahead (sibling s), RF1/ORIGINAL stays behind it
git checkout -q "$OT/ORIGINAL" && git nr s >/dev/null && case_commit s.py 'S = 1' "feat: add s" || fail "stale: s"
git integra --yes -m "feat(s): module s" >/dev/null 2>&1 || fail "stale: integra s"
git push -q origin "$OT/ORIGINAL" 2>/dev/null || fail "stale: push OT"

git checkout -q "$RF/ORIGINAL" && git nr a >/dev/null && case_commit a.py 'A = 1' "feat: add a" || fail "stale: a"
before="$(case_state)"
out="$(git integra --yes -m "feat(a): module a" 2>&1)" && fail "stale: integrated into a stale ORIGINAL"
grep -q 'behind' <<<"$out" && grep -q 'git subir' <<<"$out" && [ "$(case_state)" = "$before" ] &&
	ok "stale: target ORIGINAL behind its parent refused, hint git subir, nothing changed" || fail "stale: refusal: $out"

# after git subir on the ORIGINAL the same integration goes through
git checkout -q "$RF/ORIGINAL" && git subir >/dev/null 2>&1 || fail "stale: subir"
git checkout -q "$RF/a"
git integra --yes -m "feat(a): module a" >/dev/null 2>&1 || fail "stale: integra a after subir"
[ "$(git branch --show-current)" = "$RF/ORIGINAL" ] && [ "$(git log -1 --format=%s)" = "feat(a): module a" ] &&
	ok "stale: up-to-date target ORIGINAL integrates" || fail "stale: integra after subir"
