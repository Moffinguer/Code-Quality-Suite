#!/usr/bin/env bash
# Case ci_tags_refs: scripts/flow-check/tags-refs.sh (TC3, TC6, G7) on a throwaway repo.
# Standalone: bash tests/hooks/cases/ci_tags_refs.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_tags_refs
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
Z=0000000000000000000000000000000000000000
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
echo 1 >f
git add -A
# why: commit-tree runs no hook; the suite installed by earlier cases would judge these fixtures
a="$(git commit-tree "$(git write-tree)" -m "chore: a")" || fail "commit a"
b="$(git commit-tree "$(git write-tree)" -p "$a" -m "chore: b")" || fail "commit b"
git update-ref refs/heads/main "$b"

# local_run REF OLD NEW: run the pre-push entry; prints findings, returns 1 when any.
local_run() {
	bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags-refs.sh"; shift; fc_tags_refs_local "$@"; fc_status' _ "$SUITE" "$@" 2>&1
}

out="$(local_run refs/tags/ot/1.0.0/x "$Z" "$a")" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "ot/ tags are not published" <<<"$out" && ok "push of ot/ tag refused" || fail "ot tag rc=$rc out=$out"
local_run refs/tags/1.0.0 "$Z" "$a" >/dev/null && ok "release tag not judged here" || fail "release tag"
local_run refs/ot/1.0.0/x "$Z" "$a" >/dev/null && ok "new hidden ref allowed" || fail "new hidden"
local_run refs/ot/1.0.0/x "$a" "$a" >/dev/null && ok "unchanged hidden ref allowed" || fail "same hidden"
out="$(local_run refs/ot/1.0.0/x "$a" "$b")" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "hidden ref moved" <<<"$out" && ok "hidden ref move refused" || fail "move rc=$rc out=$out"
out="$(local_run refs/ot/1.0.0/x "$a" "$Z")" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "hidden ref deleted" <<<"$out" && ok "hidden ref delete refused" || fail "del rc=$rc out=$out"
for br in develop main; do
	out="$(local_run "refs/heads/$br" "$a" "$Z")" && rc=0 || rc=$?
	[ "$rc" = 1 ] && grep -q "protected branch deleted" <<<"$out" && ok "$br delete refused" || fail "$br rc=$rc out=$out"
done
local_run refs/heads/develop "$a" "$b" >/dev/null && ok "develop update allowed" || fail "develop update"

# G7: ORIGINAL with children on origin
git update-ref refs/remotes/origin/1.0.0/x/ORIGINAL "$a"
git update-ref refs/remotes/origin/1.0.0/x/kid "$a"
git update-ref refs/remotes/origin/1.0.0/y/ORIGINAL "$a"
out="$(local_run refs/heads/1.0.0/x/ORIGINAL "$a" "$Z")" && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q "^notice: .*child branches exist" <<<"$out" && grep -q "kid" <<<"$out" &&
	ok "ORIGINAL delete with a child is a notice only" || fail "orig child rc=$rc out=$out"
local_run refs/heads/1.0.0/y/ORIGINAL "$a" "$Z" >/dev/null && ok "childless ORIGINAL delete allowed" || fail "orig clean"

# CI entry
out="$(bash "$CLI" tags --ref refs/ot/1.0.0/x --before "$a" --after "$b" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "hidden ref moved" <<<"$out" && ok "CI entry judges the event" || fail "ci rc=$rc out=$out"

# weekly CHANGELOG hashes
printf '# C\n\n- x ([%s](https://h/commit/%s))\n' "${a:0:7}" "$a" >CHANGELOG.md
out="$(bash "$CLI" tags --ref refs/heads/main --before "$a" --after "$b" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && ok "hashes not checked outside the weekly run" || fail "non-weekly rc=$rc out=$out"
out="$(QS_FC_WEEKLY=1 bash "$CLI" tags --ref refs/heads/main --before "$a" --after "$b" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && ok "weekly: reachable hash passes" || fail "weekly good rc=$rc out=$out"
printf -- '- y (https://h/commit/%s)\n' "1111111111111111111111111111111111111111" >>CHANGELOG.md
out="$(QS_FC_WEEKLY=1 bash "$CLI" tags --ref refs/heads/main --before "$a" --after "$b" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "no branch or tag reaches" <<<"$out" && ok "weekly: unreachable hash reported" || fail "weekly bad rc=$rc out=$out"

# one push deleting the ORIGINAL and all its children passes; a child left behind is reported
git update-ref refs/remotes/origin/2.0.0/p/ORIGINAL "$a"
git update-ref refs/remotes/origin/2.0.0/p/a "$a"
git update-ref refs/remotes/origin/2.0.0/p/b "$a"
FC_PUSH_DELETED=$'refs/heads/2.0.0/p/a\nrefs/heads/2.0.0/p/b\nrefs/heads/2.0.0/p/ORIGINAL' \
	local_run refs/heads/2.0.0/p/ORIGINAL "$a" "$Z" >/dev/null && ok "ORIGINAL and all children deleted in one push passes" || fail "atomic delete"
out="$(FC_PUSH_DELETED=$'refs/heads/2.0.0/p/a\nrefs/heads/2.0.0/p/ORIGINAL' local_run refs/heads/2.0.0/p/ORIGINAL "$a" "$Z")" && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q "^notice:" <<<"$out" && grep -q "exist on origin: b" <<<"$out" && ok "child left behind still noticed" || fail "left child rc=$rc out=$out"

# a RELEASE branch replaces the ORIGINAL: it is not a child
git update-ref refs/remotes/origin/3.0.0/ORIGINAL "$a"
git update-ref refs/remotes/origin/3.0.0/RELEASE "$a"
git update-ref refs/remotes/origin/4.0.0/q/ORIGINAL "$a"
git update-ref refs/remotes/origin/4.0.0/q/RELEASE "$a"
local_run refs/heads/3.0.0/ORIGINAL "$a" "$Z" >/dev/null && ok "ORIGINAL deleted, version RELEASE left: passes" || fail "version release"
local_run refs/heads/4.0.0/q/ORIGINAL "$a" "$Z" >/dev/null && ok "OT ORIGINAL deleted, OT RELEASE left: passes" || fail "ot release"
git update-ref refs/remotes/origin/3.0.0/kid "$a"
out="$(local_run refs/heads/3.0.0/ORIGINAL "$a" "$Z")" && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q "^notice:" <<<"$out" && grep -q "exist on origin: kid" <<<"$out" && ! grep -q "RELEASE" <<<"$out" && ok "real child still noticed next to RELEASE" || fail "kid rc=$rc out=$out"
