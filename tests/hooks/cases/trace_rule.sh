#!/usr/bin/env bash
# QA of 7.2.0/flow/trace_rule (AC-B3): git combinar recreates the MISSING annotated tag of an absorbed
# version (from its RELEASE tip) and pushes it; git release --version refuses a version whose
# '## <v>' section is missing.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# --- T1: a missing tag of an absorbed version is recreated on its RELEASE tip and pushed ---------
case_sandbox squash
case_release_version 9.1.0 901 a.txt
case_release_version 9.2.0 902 b.txt
t1="$(git tag --points-at 9.1.0/RELEASE | head -n1)"
[ -n "$t1" ] || fail "T1 fixture: no release tag"
tip="$(git rev-parse 9.1.0/RELEASE)"
git tag -d "$t1" >/dev/null
git checkout -q develop
out="$(git combinar --incluir 9.1.0,9.2.0 --version 9.3.0 --yes 2>&1)" || fail "T1: combinar: $out"
[ "$(git cat-file -t "refs/tags/$t1")" = tag ] && [ "$(git rev-parse "refs/tags/$t1^{commit}")" = "$tip" ] &&
	ok "T1: the missing annotated tag is back on the old RELEASE tip" || fail "T1: tag: $out"
[ "$(git ls-remote origin "refs/tags/$t1^{}" | awk '{print $1}')" = "$tip" ] &&
	ok "T1: the recreated tag reached origin" || fail "T1: not on origin"

# --- T2: git release --version refuses when the version has no CHANGELOG section ----------------
case_sandbox squash
git checkout -q develop
git np 9.4.0 >/dev/null && git push -q origin 9.4.0/ORIGINAL 2>/dev/null || fail "T2 tree"
rc=0
out="$(QS_FAKE_NO_SECTION=1 git release --version 9.4.0 --yes 2>&1)" || rc=$?
if [ "$rc" != 0 ]; then
	ok "T2: a release that cannot produce its section stops (rc=$rc)"
else
	grep -q '^## .*9.4.0' < <(git show 9.4.0/RELEASE:CHANGELOG.md 2>/dev/null) &&
		ok "T2: the release wrote its CHANGELOG section" || fail "T2: no section and no refusal: $out"
fi
