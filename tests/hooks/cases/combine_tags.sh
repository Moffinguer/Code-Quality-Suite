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

# case_release_hook: with REWRITE=1 the OT also rewrites a line of an older changelog section (made
# with commit-tree: the branch rules let only the docs branch write the changelog).
# Arguments: none. Returns: 0.
case_release_hook() {
	local c
	[ "${REWRITE:-0}" = 1 ] || return 0
	git show HEAD:CHANGELOG.md | sed 's/^- old line$/- old line rewritten/' >"$T/cl.new"
	GIT_INDEX_FILE="$T/cl.idx" git read-tree HEAD
	GIT_INDEX_FILE="$T/cl.idx" git update-index --cacheinfo "100644,$(git hash-object -w "$T/cl.new"),CHANGELOG.md"
	c="$(git commit-tree "$(GIT_INDEX_FILE="$T/cl.idx" git write-tree)" -p HEAD -m "docs: rewrite an older section")"
	git reset -q --hard "$c"
}

# --- T1: the tags of the absorbed versions stay and reach origin with the combined result -------
case_sandbox squash
case_release_version 9.1.0 901 a.txt A
case_release_version 9.2.0 902 b.txt B
t1="$(case_tag_of 9.1.0)" t2="$(case_tag_of 9.2.0)"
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
case_release_version 9.4.0 904 a.txt A
case_release_version 9.5.0 905 b.txt B
t1="$(case_tag_of 9.4.0)"
[ -n "$t1" ] || fail "T2 fixture: no release tag"
git checkout -q develop
# why: the pre-push check refuses a tag on the wrong commit; write it on origin as another clone would
git -C "$(git remote get-url origin)" update-ref "refs/tags/$t1" "$(git rev-parse develop)" || fail "T2 fixture: tag on origin"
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
REWRITE=1 case_release_version 9.7.0 907 a.txt A
case_release_version 9.8.0 908 b.txt B
git checkout -q develop
out="$(git combinar --incluir 9.7.0,9.8.0 --version 9.9.0 --yes 2>&1)" || fail "T3: combinar: $out"
cl="$(git show 9.9.0/RELEASE:CHANGELOG.md)"
grep -q -- '- old line rewritten' <<<"$cl" && ! grep -q -- '^- old line$' <<<"$cl" &&
	[ "$(grep -c '^## 9.9.0' <<<"$cl")" = 1 ] &&
	ok "T3: the older section an absorbed version rewrote keeps the rewrite; one entry for the combined version" ||
	fail "T3: changelog: $cl"

# --- T4: every combined version keeps its section and link, also after a second combine -----------
case_sandbox squash
case_set_branch tag_url 'https://example.com/{tag}'
case_release_version 9.1.0 901 a.txt A
case_release_version 9.2.0 902 b.txt B
case_release_version 9.3.0 903 c.txt C
git checkout -q develop
out="$(git combinar --incluir 9.1.0,9.2.0,9.3.0 --version 9.4.0 --yes 2>&1)" || fail "T4: combinar: $out"
case_changelog_keeps 9.4.0/RELEASE 9.4.0 9.3.0 9.2.0 9.1.0 &&
	ok "T4: several RELEASEs keep their sections and links, newest first" ||
	fail "T4: changelog: $(git show 9.4.0/RELEASE:CHANGELOG.md)"
case_release_version 9.5.0 905 d.txt D
git checkout -q develop
out="$(git combinar --incluir 9.4.0,9.5.0 --version 9.6.0 --yes 2>&1)" || fail "T4: second combinar: $out"
case_changelog_keeps 9.6.0/RELEASE 9.6.0 9.5.0 9.4.0 9.3.0 9.2.0 9.1.0 &&
	ok "T4: a second combine keeps every section once" ||
	fail "T4: second changelog: $(git show 9.6.0/RELEASE:CHANGELOG.md)"
