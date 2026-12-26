#!/usr/bin/env bash
# git solape: no overlap, same file, real conflict, parent and child, a branch that is only on
# origin, integrated branches, JSON, errors and an unreachable origin.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# solape ARG...: run git solape; sets OUT (stdout and stderr) and RC (its exit status).
solape() { OUT="$(git solape "$@" 2>&1)" && RC=0 || RC=$?; }

# change BRANCH FILE LINE TEXT: one commit on BRANCH, without hooks, that replaces line LINE of
# FILE with TEXT, and push it to origin.
change() {
	git checkout -q "$1"
	sedi "$3s/.*/$4/" "$2"
	git commit -q -a --no-verify -m "feat: $4" || fail "commit on $1"
	git push -q --no-verify origin "$1" 2>/dev/null || fail "push $1"
}

case_sandbox squash
V=9.0.0
git np "$V" >/dev/null || fail "tree $V"
printf '%s\n' one two three four five six seven eight nine >shared.txt
printf '%s\n' alpha >other.txt
git add shared.txt other.txt
git commit -q --no-verify -m "chore: base files" || fail "base files"
git push -q --no-verify origin "$V/ORIGINAL" 2>/dev/null || fail "push of the tree"
F="$V/ot"
git np ot >/dev/null || fail "np ot"
for b in mine same clash apart remote idle; do
	git branch -q --no-track "$F/$b" "$F/ORIGINAL" || fail "branch $b"
done
change "$F/mine" shared.txt 1 mine

solape
[ "$RC" = 0 ] && grep -q 'no overlap' <<<"$OUT" &&
	ok "no overlap: exit 0; the parent and the empty siblings are not listed" || fail "no overlap ($RC): $OUT"

change "$F/same" shared.txt 9 same
change "$F/clash" shared.txt 1 clash
change "$F/apart" other.txt 1 apart
change "$F/remote" shared.txt 5 remote
git checkout -q "$F/mine"
git branch -q -D "$F/remote"
before="$(case_state refs/heads)"
solape
[ "$RC" = 1 ] || fail "overlap: exit $RC: $OUT"
grep -A1 "^$F/same  ($V)  \"feat: same\"" <<<"$OUT" | grep -q 'same file      shared.txt' &&
	ok "same file, with branch, version and subject" || fail "same file: $OUT"
grep -A1 "^$F/clash " <<<"$OUT" | grep -q 'will conflict  shared.txt' && ok "a real conflict" || fail "conflict: $OUT"
grep -A1 "^$F/remote " <<<"$OUT" | grep -q 'same file      shared.txt' &&
	ok "a branch that is only on origin" || fail "remote only: $OUT"
grep -qE "^$F/(apart|idle|ORIGINAL) " <<<"$OUT" && fail "listed a branch without shared files: $OUT"
grep -q "^$V/ORIGINAL " <<<"$OUT" && fail "listed a parent: $OUT"
[ "$(case_state refs/heads)" = "$before" ] && ok "no branch, index or work tree change" || fail "state changed"

solape "$F/clash" --json
[ "$RC" = 1 ] && python3 -c '
import json, sys
d = json.loads(sys.argv[1])
states = {o["branch"].rsplit("/", 1)[1]: o["files"][0]["state"] for o in d["overlaps"]}
assert d["fetched"] is True and states["mine"] == "will conflict" and states["same"] == "same file", d
' "$OUT" && ok "--json for a named branch" || fail "json ($RC): $OUT"

# parent and child
git checkout -q "$F/ORIGINAL"
solape
[ "$RC" = 0 ] && ok "a parent and its children are not an overlap" || fail "parent ($RC): $OUT"

# integrated branches are left out
git checkout -q "$F/same"
git integra --keep --yes -m "feat: integrate same" >/dev/null 2>&1 </dev/null || fail "integra same"
git checkout -q "$F/mine"
solape
[ "$RC" = 1 ] && ! grep -q "^$F/same " <<<"$OUT" && ok "a squashed branch is left out" || fail "integrated ($RC): $OUT"

solape no/such
[ "$RC" = 2 ] && ok "an unknown branch is an error: exit 2" || fail "unknown ($RC): $OUT"
solape --bad
[ "$RC" = 2 ] && ok "an unknown option is an error: exit 2" || fail "option ($RC): $OUT"

git remote set-url origin "$CASE_REPO.missing"
solape
[ "$RC" = 1 ] && grep -q 'cannot be reached' <<<"$OUT" && grep -q "^$F/clash " <<<"$OUT" &&
	ok "without origin it says so and compares what is local" || fail "offline ($RC): $OUT"
