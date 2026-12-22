#!/usr/bin/env bash
# Case ci_develop: scripts/flow-check/develop.sh, HC4 (shape of the commits on develop).
# Standalone: bash tests/hooks/cases/ci_develop.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_develop
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
Z=0000000000000000000000000000000000000000
git init -q -b develop "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
export QS_BR_MAINLINE=develop

# mk SUBJECT BODY [PARENT...]: commit-tree (no hook) on the index tree; prints the sha
mk() {
	local m="$1" b="$2" args=() p
	shift 2
	for p in "$@"; do args+=(-p "$p"); done
	git commit-tree "$(git write-tree)" ${args[@]+"${args[@]}"} -m "$m" -m "$b"
}
# run AFTER BEFORE: run the check as a develop push; sets rc and out
run() {
	out="$(bash "$CLI" develop --ref refs/heads/develop --before "$2" --after "$1" 2>&1)" && rc=0 || rc=$?
}

echo seed >f
git add -A
base="$(mk "chore: seed" "x")"

c="$(mk "chore(release): 1.0.0 (#7)" "Refs: 1.0.0/RELEASE -> develop" "$base")"
git tag -a 1.0.0 -m x "$c"
run "$c" "$base"
[ "$rc" = 0 ] && [ -z "$out" ] && ok "release commit with tag and (#n) passes" || fail "release rc=$rc out=$out"

printf '| row |\n' >KNOWN_BUGS.md
git add KNOWN_BUGS.md
bug="$(mk "docs(bugs): x" "Known-bug: 2026-01-01 x" "$c")"
git read-tree "$c"
run "$bug" "$c"
[ "$rc" = 0 ] && ok "bug-row commit alone passes" || fail "bug rc=$rc out=$out"

# a bug-row commit that also changes f (tree differs from its parent in two files)
echo more >f
printf '| row |\n' >KNOWN_BUGS.md
git add f KNOWN_BUGS.md
bad="$(mk "docs(bugs): y" "Known-bug: 2026-01-01 y" "$c")"
run "$bad" "$c"
[ "$rc" = 1 ] && grep -q "touches more than" <<<"$out" && ok "bug-row touching other files refused" || fail "bugfiles rc=$rc out=$out"

other="$(mk "feat: side" "x" "$base")"
mg="$(mk "chore(release): 1.0.0" "Refs: 1.0.0/RELEASE -> develop" "$c" "$other")"
run "$mg" "$c"
[ "$rc" = 1 ] && grep -q "merge commit" <<<"$out" && ok "merge commit refused" || fail "merge rc=$rc out=$out"

np="$(mk "chore(release): 2.0.0" "Refs: 2.0.0/RELEASE -> develop" "$c")"
run "$np" "$c"
[ "$rc" = 0 ] && grep -q "pending" <<<"$out" && ok "missing tag is pending on the push event" || fail "pending rc=$rc out=$out"
QS_FC_WEEKLY=1 run "$np" "$c"
[ "$rc" = 1 ] && grep -q "has no tag '2.0.0'" <<<"$out" && ok "missing tag is an error in the weekly run" || fail "weekly rc=$rc out=$out"
grep -Eq "recreate it: git tag -a -m 'Release 2\.0\.0' 2\.0\.0 [0-9a-f]{40} && git push origin refs/tags/2\.0\.0" <<<"$out" &&
	[ -z "$(git tag -l 2.0.0)" ] && ok "the weekly error prints the recreate command and writes no tag" || fail "recreate command: $out"

nr="$(mk "chore(release): 1.0.0" "no refs" "$c")"
run "$nr" "$c"
[ "$rc" = 1 ] && grep -q "lacks 'Refs: 1.0.0/RELEASE -> develop'" <<<"$out" && ok "release commit without Refs refused" || fail "norefs rc=$rc out=$out"

ft="$(mk "feat: x" "x" "$c")"
run "$ft" "$c"
[ "$rc" = 1 ] && grep -q "neither a release commit nor a bug row" <<<"$out" && ok "plain commit refused" || fail "plain rc=$rc out=$out"

bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/develop.sh"; fc_develop_local refs/heads/develop "$2" "$3"; fc_status' _ "$SUITE" "$c" "$ft" >/dev/null 2>&1 &&
	fail "local entry passed a plain commit" || ok "local entry refuses a plain commit"
bash "$CLI" develop --ref refs/heads/other --before "$Z" --after "$ft" >/dev/null 2>&1 && ok "other refs ignored" || fail "other ref"

export QS_BR_FLOW=merge
run "$ft" "$c"
[ "$rc" = 0 ] && [ -z "$out" ] && ok "flow merge: skipped silently" || fail "flow merge rc=$rc out=$out"
export QS_BR_FLOW=squash
run "$ft" "$Z"
[ "$rc" = 0 ] && [ "$(grep -c "develop created" <<<"$out")" = 1 ] && ok "new develop: one notice, not judged" || fail "new develop rc=$rc out=$out"

# --- link commits: tree of the first parent, a release tag on every other parent ---------------
git read-tree "$c"
git tag -a 0.9.0 -m x "$other"
lk="$(mk "chore(history): link tagged versions into develop" "x" "$c" "$other")"
run "$lk" "$c"
[ "$rc" = 0 ] && [ -z "$out" ] && ok "link commit passes, the commits it brings are not judged" || fail "link rc=$rc out=$out"

untagged="$(mk "feat: untagged side" "x" "$base")"
git tag light "$untagged"
git tag 0.8.0 "$untagged"
bad="$(mk "chore(history): link tagged versions into develop" "x" "$c" "$other" "$untagged")"
run "$bad" "$c"
[ "$rc" = 1 ] && grep -q "merge commit" <<<"$out" && ok "link with a parent without an annotated release tag refused" || fail "untagged rc=$rc out=$out"

echo changed >f
git add f
bad="$(mk "chore(history): link tagged versions into develop" "x" "$c" "$other")"
git read-tree "$c"
run "$bad" "$c"
[ "$rc" = 1 ] && grep -q "merge commit" <<<"$out" && ok "link that changes the tree refused" || fail "tree rc=$rc out=$out"

git tag -a 0.7.0 -m x "$base"
stale="$(mk "chore(release): 0.9.0" "Refs: 0.9.0/RELEASE -> develop" "$base")"
bad="$(mk "chore(history): link tagged versions into develop" "x" "$stale" "$c")"
run "$bad" "$c"
[ "$rc" = 1 ] && grep -q "first-parent line" <<<"$out" && ok "link with the old develop as second parent refused" || fail "foxtrot rc=$rc out=$out"
