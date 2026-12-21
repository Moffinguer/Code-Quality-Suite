#!/usr/bin/env bash
# QA of 7.2.1/flow/combine_tags: git combinar keeps (never deletes) the annotated release tag of
# every absorbed version and pushes them with the combined result in the same atomic push; a tag
# that origin holds on another commit stops the run before anything changes.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# released VERSION OT FILE TEXT: tree VERSION with one OT adding FILE with TEXT; the OT release and
# the version release. Fails with the step name.
released() {
	local v="$1" ot="$2" file="$3" c
	git checkout -q develop
	git np "$v" >/dev/null && git push -q origin "$v/ORIGINAL" 2>/dev/null || fail "tree $v"
	git np "$ot" >/dev/null && git nr work >/dev/null || fail "OT $v/$ot"
	printf '%s\n' "$4" >"$file"
	git add "$file"
	git commit -q -m "feat: add $file" || fail "commit $file"
	# REWRITE=1: the OT also rewrites a line of an older changelog section (made with commit-tree:
	# the branch rules let only the docs branch write the changelog)
	if [ "${REWRITE:-0}" = 1 ]; then
		git show HEAD:CHANGELOG.md | sed 's/^- old line$/- old line rewritten/' >"$T/cl.new"
		GIT_INDEX_FILE="$T/cl.idx" git read-tree HEAD
		GIT_INDEX_FILE="$T/cl.idx" git update-index --cacheinfo "100644,$(git hash-object -w "$T/cl.new"),CHANGELOG.md"
		c="$(git commit-tree "$(GIT_INDEX_FILE="$T/cl.idx" git write-tree)" -p HEAD -m "docs: rewrite an older section")"
		git reset -q --hard "$c"
	fi
	git integra --yes -m "feat($ot): add $file" >/dev/null 2>&1 || fail "integra $v/$ot"
	git push -q origin "$v/$ot/ORIGINAL" 2>/dev/null || true
	git release --yes >/dev/null 2>&1 || fail "OT release $v/$ot"
	git checkout -q develop
	git release --version "$v" --yes >/dev/null 2>&1 || fail "version release $v"
}

# tag_of VERSION: the annotated tag git release made for VERSION/RELEASE (empty when none).
tag_of() {
	local t
	for t in $(git tag --points-at "$1/RELEASE"); do
		printf '%s' "$t"
		return 0
	done
}

# --- T1: the tags of the absorbed versions stay and reach origin with the combined result -------
case_sandbox squash
released 9.1.0 901 a.txt A
released 9.2.0 902 b.txt B
t1="$(tag_of 9.1.0)" t2="$(tag_of 9.2.0)"
[ -n "$t1" ] && [ -n "$t2" ] || fail "T1 fixture: no release tag (t1='$t1' t2='$t2')"
o1="$(git rev-parse "refs/tags/$t1")" o2="$(git rev-parse "refs/tags/$t2")"
c1="$(git rev-parse "refs/tags/$t1^{commit}")"
git checkout -q develop
out="$(git combinar --incluir 9.1.0,9.2.0 --version 9.3.0 --yes 2>&1)" || fail "T1: combinar: $out"
[ "$(git rev-parse "refs/tags/$t1")" = "$o1" ] && [ "$(git rev-parse "refs/tags/$t2")" = "$o2" ] &&
	[ "$(git cat-file -t "$o1")" = tag ] && ! grep -q "tag.*deleted" <<<"$out" && grep -q "tag:    $t1 kept" <<<"$out" &&
	ok "T1: both annotated tags still exist, unchanged, and the plan says kept, not deleted" ||
	fail "T1: local tags changed: $out"
remote="$(git ls-remote --tags origin | awk '{print $2}')"
grep -qx "refs/tags/$t1" <<<"$remote" && grep -qx "refs/tags/$t2" <<<"$remote" &&
	[ "$(git ls-remote origin "refs/tags/$t1^{}" | awk '{print $1}')" = "$c1" ] &&
	ok "T1: both tags are on origin, on the old RELEASE tips" || fail "T1: origin tags: $remote"

# --- T2: a tag on another commit on origin stops the run, nothing changes ------------------------
case_sandbox squash
released 9.4.0 904 a.txt A
released 9.5.0 905 b.txt B
t1="$(tag_of 9.4.0)"
[ -n "$t1" ] || fail "T2 fixture: no release tag"
git checkout -q develop
git push -q origin "develop:refs/tags/$t1" 2>/dev/null || fail "T2 fixture: tag on origin"
rc=0
out="$(git combinar --incluir 9.4.0,9.5.0 --version 9.6.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'another commit on origin' <<<"$out" &&
	! git rev-parse -q --verify 9.6.0/RELEASE >/dev/null && git rev-parse -q --verify "refs/tags/$t1" >/dev/null &&
	ok "T2: a tag on another commit on origin stops combinar before any change" || fail "T2: rc=$rc $out"

# --- T3: an absorbed version that rewrote an older changelog section keeps that rewrite --------
case_sandbox squash
printf '# Changelog\n\n## [8.0.0] - 2026-01-01\n\n- old line\n\n[8.0.0]: https://example.com/8.0.0\n' >CHANGELOG.md
git add CHANGELOG.md
git commit -q -m "docs: add changelog" || fail "T3 fixture: changelog"
git push -q origin develop 2>/dev/null || true
REWRITE=1 released 9.7.0 907 a.txt A
released 9.8.0 908 b.txt B
git checkout -q develop
out="$(git combinar --incluir 9.7.0,9.8.0 --version 9.9.0 --yes 2>&1)" || fail "T3: combinar: $out"
cl="$(git show 9.9.0/RELEASE:CHANGELOG.md)"
grep -q -- '- old line rewritten' <<<"$cl" && ! grep -q -- '^- old line$' <<<"$cl" &&
	[ "$(grep -c '^## 9.9.0' <<<"$cl")" = 1 ] &&
	ok "T3: the older section an absorbed version rewrote keeps the rewrite; one entry for the combined version" ||
	fail "T3: changelog: $cl"
