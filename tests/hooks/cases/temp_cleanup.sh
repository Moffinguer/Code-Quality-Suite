#!/usr/bin/env bash
# temp_cleanup (7.2.0/flow/temp_cleanup): git integra deletes the integrated final locally and on
# origin by default (one atomic push of the ORIGINAL and the deletion), --keep opts out; the OT
# release lists a kept final whose origin copy went stale as safe to delete instead of refusing.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

V=9.4.0 OT="$V/700"
case_sandbox squash
export QS_PUBLISH=0
git np "$V" >/dev/null && git np 700 >/dev/null || fail "tc: tree $OT"
git push -q origin "$V/ORIGINAL" "$OT/ORIGINAL" 2>/dev/null || fail "tc: push ORIGINALs"

# mk F FILE: a final F with one commit, published
mk() {
	git checkout -q "$OT/ORIGINAL" && git nr "$1" >/dev/null && case_commit "$2" 'X = 1' "feat: add $1" &&
		git push -q origin "$OT/$1" 2>/dev/null || fail "tc: final $1"
}

# T1 default: final gone locally and on origin, the ORIGINAL pushed in the same go
mk a a.py
git integra -m "feat(a): module a" >/dev/null 2>&1 || fail "tc: integra a"
! case_local_has "$OT/a" && ! case_on_origin "$OT/a" &&
	[ "$(git rev-parse "$OT/ORIGINAL")" = "$(git rev-parse "origin/$OT/ORIGINAL" 2>/dev/null || git ls-remote origin "refs/heads/$OT/ORIGINAL" | cut -f1)" ] &&
	ok "T1: integrated final deleted locally and on origin, ORIGINAL pushed" || fail "tc: T1"

# T2 --keep: the final stays (local and origin)
mk b b.py
git integra --keep -m "feat(b): module b" >/dev/null 2>&1 || fail "tc: integra b"
case_local_has "$OT/b" && case_on_origin "$OT/b" && ok "T2: --keep keeps the final" || fail "tc: T2"

# T3 the kept final has a stale origin copy (rebased): the OT release lists it as safe to delete
out="$(git release --ot "$OT" -n 2>&1 || true)"
grep -q "safe to delete.*$OT/b" <<<"$out" && ! grep -q 'diverged' <<<"$out" &&
	ok "T3: OT release audit lists the integrated final as safe to delete" || fail "tc: T3: $out"
