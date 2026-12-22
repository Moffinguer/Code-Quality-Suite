#!/usr/bin/env bash
# Case: pre-push judges the pushed REMOTE branch, whatever the source is (7.2.1 prepush_sha_src).
# `git push origin <sha>:refs/heads/x` used to skip every branch rule because its local ref is a sha.
# Now an invalid name and a force-push are refused from a sha source too; the behind-parent rule
# stays bypassed for a sha source (git bug-conocido pushes finals that way).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

V=9.8.0 OT=100 RF=RF1
case_fresh_tree "$V" "$OT" "$RF"
git nr w >/dev/null && case_commit w.py 'W = 1' "feat: add w" || fail "final w"
sha="$(git rev-parse HEAD)"

# an invalid branch name from a sha is refused (it was let through)
case_refused "does not follow" git push origin "$sha:refs/heads/badname"
git ls-remote --exit-code origin refs/heads/badname >/dev/null 2>&1 &&
	fail "badname reached origin" || ok "a sha pushed to an invalid branch name is refused"

# a valid name from a sha passes
git push -q origin "$sha:refs/heads/$V/$OT/$RF/viasha" 2>/dev/null &&
	ok "a sha pushed to a valid final branch passes" || fail "valid sha push refused"

# a force-push of an ORIGINAL from a sha is refused
orig="$V/$OT/$RF/ORIGINAL"
old="$(git rev-parse develop)"
case_refused "force-push" git push -f origin "$old:refs/heads/$orig"

# a final behind its parent is refused from a sha too, unless the push asks for the bypass
# (git bug-conocido does it)
plumb_commit both "$V/$OT/$RF/ORIGINAL" up.txt up "fix: parent moves" >/dev/null
case_refused "is behind its parent" git push origin "$sha:refs/heads/$V/$OT/$RF/viasha2"
QUALITY_SKIP_PARENT_CHECK=1 git push -q origin "$sha:refs/heads/$V/$OT/$RF/viasha2" 2>/dev/null &&
	ok "the behind-parent bypass works for a sha source" || fail "behind-parent sha push refused"
