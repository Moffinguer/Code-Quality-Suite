#!/usr/bin/env bash
# Case ci_tags_trace: scripts/flow-check/tags-trace.sh, TC2 (a combined version keeps its tag and section).
# Standalone: bash tests/hooks/cases/ci_tags_trace.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_tags_trace
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
R=refs/heads/2.0.0/RELEASE
git init -q --bare "$T/o.git"
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git remote add origin "$T/o.git"
# why: the sandbox origin is edited with plumbing, never pushed to: the installed pre-push would
# judge the fixture (immutable tags, messages) and this case tests the CI check only
echo "$T/r/.git/objects" >"$T/o.git/objects/info/alternates"
# oset REF SHA: point REF of the sandbox origin at SHA. No output.
oset() { git -C "$T/o.git" update-ref "$1" "$2"; }
# odel REF: delete REF of the sandbox origin. No output.
odel() { git -C "$T/o.git" update-ref -d "$1"; }

# mk VERSION SECTIONS MESSAGE PARENT...: commit-tree (no hook) with that VERSION and changelog.
mk() {
	local v="$1" secs="$2" msg="$3" p=() s
	shift 3
	for s in "$@"; do p+=(-p "$s"); done
	echo "$v" >VERSION
	# why: the tags pushed through the installed pre-push must pass TC1 (VERSION, section, badge)
	printf '<!-- qs:version -->[![version %s](https://img.shields.io/badge/version-%s-blue)](CHANGELOG.md)<!-- /qs:version -->\n' "$v" "$v" >README.md
	{
		echo '# Changelog'
		for s in $secs; do printf '\n## [%s] - 2026-01-01\n- x\n' "$s"; done
		echo
		# why: the repository checks of the installed pre-push want a link for every [x] heading
		for s in $secs; do printf '[%s]: https://example.com/%s\n' "$s" "$s"; done
	} >CHANGELOG.md
	git add -A
	git commit-tree "$(git write-tree)" "${p[@]}" -m "$msg"
}
# run REF BEFORE AFTER: the CI entry; sets rc and out.
run() {
	out="$(bash "$CLI" tags --ref "$1" --before "$2" --after "$3" 2>&1)" && rc=0 || rc=$?
}
c1="$(mk 1.0.0 "1.0.0" "chore(release): 1.0.0")"
c2="$(mk 1.1.0 "1.1.0 1.0.0" "chore(release): 1.1.0" "$c1")"
k="$(mk 2.0.0 "2.0.0 1.1.0 1.0.0" "chore(combine): 2.0.0

Squashes: 1.0.0/RELEASE $c1
Squashes: 1.1.0/RELEASE $c2" "$c2")"
git update-ref "$R" "$k"
git tag -a 1.0.0 -m x "$c1"
git tag -a 1.1.0 -m x "$c2"
git tag -a 2.0.0 -m x "$k"
oset "$R" "$k"
for t in 1.0.0 1.1.0 2.0.0; do oset "refs/tags/$t" "$(git rev-parse "refs/tags/$t")"; done

run "$R" "$c2" "$k"
[ "$rc" = 0 ] && [ -z "$out" ] && ok "1.0.0 + 1.1.0 into 2.0.0: 3 tags and 3 sections pass" || fail "good combine rc=$rc out=$out"

odel refs/tags/1.0.0
run "$R" "$c2" "$k"
[ "$rc" = 1 ] && grep -q "1.0.0: version 1.0.0 was combined.*no tag" <<<"$out" && ok "a missing tag is reported" || fail "no tag rc=$rc out=$out"
cmd="git tag -a -m 'Release 1.0.0' 1.0.0 $c1 && git push origin refs/tags/1.0.0"
grep -qF "recreate it: $cmd" <<<"$out" && [ -z "$(git ls-remote --tags origin refs/tags/1.0.0)" ] &&
	ok "it prints the command that recreates the tag on its RELEASE tip, and writes none" || fail "recreate command: $out"
git tag -d 1.0.0 >/dev/null
eval "${cmd%% && *}"
[ "$(git cat-file -t refs/tags/1.0.0)" = tag ] && [ "$(git rev-parse '1.0.0^{commit}')" = "$c1" ] &&
	ok "the printed command makes the annotated tag" || fail "recreated tag"
oset refs/tags/1.0.0 "$(git rev-parse refs/tags/1.0.0)"

oset refs/tags/1.1.0 "$c2" # why: a ref straight to the commit is a lightweight tag
run "$R" "$c2" "$k"
[ "$rc" = 1 ] && grep -q "tag of combined version 1.1.0 is lightweight" <<<"$out" && ok "a lightweight tag is reported" || fail "lightweight rc=$rc out=$out"
oset refs/tags/1.1.0 "$(git rev-parse refs/tags/1.1.0)"

k2="$(mk 2.0.0 "2.0.0 1.1.0" "docs(changelog): trim" "$k")"
run "$R" "$k" "$k2"
[ "$rc" = 1 ] && grep -q "removed the published '## 1.0.0' section" <<<"$out" && ok "a section removal is reported" || fail "removal rc=$rc out=$out"
k3="$(mk 2.0.0 "2.0.0 1.1.0 1.0.0 0.9.0" "docs(changelog): add" "$k")"
run "$R" "$k" "$k3"
[ "$rc" = 0 ] && ok "adding a section passes" || fail "add rc=$rc out=$out"

k4="$(mk 2.0.0 "2.0.0 1.1.0" "chore(combine): 2.0.0

Squashes: 1.0.0/RELEASE $c1
Squashes: 1.1.0/RELEASE $c2" "$c2")"
run "$R" "$c2" "$k4"
[ "$rc" = 1 ] && grep -q "has no '## 1.0.0' section although it was combined" <<<"$out" && ok "a combined version without section is reported" || fail "section rc=$rc out=$out"

odel refs/tags/1.0.0
old="$(git commit-tree "$(git rev-parse "$k^{tree}")" -p "$c2" -m "chore(combine): 2.0.0

Squashes: 1.0.0/RELEASE $c1")"
# a later push that does not carry the combine commit is not judged; the date plays no part
run refs/heads/x "$old" "$old"
[ "$rc" = 0 ] && [ -z "$out" ] && ok "an empty range checks nothing" || fail "empty rc=$rc out=$out"
QS_FC_WEEKLY=1 run refs/heads/x "" "$old"
[ "$rc" = 0 ] && grep -q "^notice: tags: 1.0.0" <<<"$out" && ok "the weekly run scans the history and only gives notices" || fail "weekly rc=$rc out=$out"
out="$(bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags.sh"; . "$1/scripts/flow-check/tags-trace.sh"; fc_tags_trace refs/tags/2.0.0 "$2" "$3" origin' _ "$SUITE" "$c2" "$old" 2>&1)"
[ -z "$out" ] && ok "tag refs are left to the other parts" || fail "tag ref out=$out"
