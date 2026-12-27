#!/usr/bin/env bash
# Cases of git changelog --escribir on the DOCS branch: refusals (D1, D2), the two commits and the
# rerun (D3), the reviewed text that git release keeps (D4), the section of a version published as
# a tag only (D5) and the preview that changes nothing (D6).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

V=6.0.0
case_sandbox squash

# ot_work OT FINAL SUBJECT: create the OT under the version with one final branch holding one
# commit, and integrate it into the OT. Arguments: $1 OT, $2 final (also the file name), $3
# commit subject. Returns: 0. Errors: exits through fail when a step does not work.
ot_work() {
	git checkout -q "$V/ORIGINAL"
	git np "$1" >/dev/null && git nr "$2" >/dev/null || fail "branches of $1"
	case_commit "$2.txt" "$2" "$3"
	git integra --yes -m "$3" >/dev/null 2>&1 || fail "integra $2"
	git push -q origin "$V/$1/ORIGINAL" 2>/dev/null || fail "push $1"
}

# tag_only VERSION: make a release that is on no branch: a commit on develop with a CHANGELOG.md
# holding only the section of VERSION, and the annotated tag VERSION on it (local).
# Arguments: $1 version. Returns: 0. Errors: exits through fail.
tag_only() {
	local tree c
	tree="$(case_tree_with develop CHANGELOG.md "$(printf '# Changelog\n\n## %s - 2026-01-01\n\n### Fixed\n\n- Old fix %s (abc1234; old)' "$1" "$1")")"
	c="$(case_tree_commit "$(git rev-parse develop)" "$tree" "chore: release $1")"
	git tag -a -m "Release $1 ($1)" "$1" "$c" || fail "tag $1"
}

# commits_on_docs: print how many commits DOCS has over the version ORIGINAL.
# Arguments: none. Returns: 0.
commits_on_docs() { git rev-list --count "$V/ORIGINAL..$V/DOCS"; }

git np "$V" >/dev/null || fail "np $V"
git push -q origin "$V/ORIGINAL" 2>/dev/null || fail "push version"
ot_work ot1 a "feat: add a"
git release --ot "$V/ot1" --yes >/dev/null 2>&1 || fail "release ot1"
ot_work ot2 b "fix: repair b"
git checkout -q "$V/ORIGINAL"
git docs >/dev/null 2>&1 || fail "git docs"
tag_only 5.9.1
tag_only 5.9.2
git -C "$CASE_REPO.git" fetch -q --no-tags "$CASE_REPO" refs/tags/5.9.1:refs/tags/5.9.1 || fail "origin tag"

git checkout -q "$V/ORIGINAL"
out="$(git changelog --escribir 2>&1)" && fail "D1: accepted on $V/ORIGINAL"
grep -q 'works only on <version>/DOCS' <<<"$out" || fail "D1: $out"
git checkout -q develop
out="$(git changelog --escribir --version "$V" 2>&1)" && fail "D1: accepted on develop"
grep -q 'works only on <version>/DOCS' <<<"$out" && ok "D1: refused off DOCS" || fail "D1: $out"

git checkout -q "$V/DOCS"
out="$(git changelog --escribir 2>&1)" && fail "D2: accepted with ot2 not released"
grep -q 'ot2: ' <<<"$out" && ! grep -q 'ot1: ' <<<"$out" && [ "$(commits_on_docs)" = 0 ] &&
	ok "D2: refused, names ot2 only, no commit" || fail "D2: $out"
git release --ot "$V/ot2" --yes >/dev/null 2>&1 || fail "release ot2"
git checkout -q "$V/DOCS"

head="$(git rev-parse HEAD)"
git changelog --version "$V" >/dev/null 2>&1 || fail "D6: preview"
[ "$(git rev-parse HEAD)" = "$head" ] && [ -z "$(git status --porcelain --untracked-files=no)" ] &&
	ok "D6: git changelog without --escribir changes nothing" || fail "D6: something changed"

out="$(git changelog --escribir 2>&1)" || fail "D1: $out"
[ "$(git log --reverse --format=%s "$V/ORIGINAL..HEAD" | tr '\n' '|')" = "docs(changelog): $V|docs(readme): version $V|" ] &&
	ok "D1: two commits, changelog and badge" || fail "D1 commits: $(git log --format=%s "$V/ORIGINAL..HEAD")"
grep -q "^## .*$V" CHANGELOG.md && grep -q '; ot1)' CHANGELOG.md && grep -q '; ot2)' CHANGELOG.md &&
	grep -q "version $V" README.md && ok "D1: section with both OTs and README badge" || fail "D1: $(cat CHANGELOG.md README.md)"
grep -q '^## 5\.9\.1 - 2026-01-01' CHANGELOG.md && grep -q 'Old fix 5.9.1' CHANGELOG.md &&
	ok "D5: the published tag without a section got its own" || fail "D5: $(cat CHANGELOG.md)"
grep -q '5\.9\.2' CHANGELOG.md && fail "D5: a tag that origin lacks was written" ||
	ok "D5: a tag that origin lacks is left out"

n="$(commits_on_docs)"
git changelog --escribir >/dev/null 2>&1 || fail "D3: second run"
[ "$(commits_on_docs)" = "$n" ] && [ "$(grep -c "^## .*$V" CHANGELOG.md)" = 1 ] &&
	ok "D3: nothing new, no commit" || fail "D3: rerun"
sedi "s/^\(## .*$V.* - \).*/\12020-01-01/" CHANGELOG.md
git commit -q -am "docs(changelog): older date" || fail "date commit"
n="$(commits_on_docs)"
git changelog --escribir >/dev/null 2>&1 || fail "D3: run after a date change"
[ "$(commits_on_docs)" = "$n" ] && ok "D3: a date alone is not a change" || fail "D3: date"
sedi 's/^- \(.*; ot1)\)/- Edited \1/' CHANGELOG.md
git commit -q -am "docs(changelog): edit a line" || fail "edit commit"
git changelog --escribir >/dev/null 2>&1 || fail "D3: run after an edit"
! grep -q Edited CHANGELOG.md && [ "$(grep -c "^## .*$V" CHANGELOG.md)" = 1 ] &&
	ok "D3: running again replaces the section" || fail "D3: $(cat CHANGELOG.md)"

sedi 's/^- \(.*; ot1)\)/- Reviewed \1/' CHANGELOG.md
git commit -q -am "docs(changelog): review" || fail "review commit"
git push -q origin "$V/DOCS" 2>/dev/null || fail "push DOCS"
git integra --yes -m "docs(changelog): entry of $V" >/dev/null 2>&1 || fail "integra DOCS"
git push -q origin "$V/ORIGINAL" 2>/dev/null || fail "push ORIGINAL"
out="$(git changelog --version "$V" 2>&1)" || fail "D4: preview: $out"
grep -q 'reviewed on DOCS, kept' <<<"$out" && grep -q -- '- Reviewed ' <<<"$out" || fail "D4 preview: $out"
out="$(git release --version "$V" --yes 2>&1)" || fail "D4: release: $out"
git show "$V/RELEASE:CHANGELOG.md" >"$T/released.md"
grep -q -- '- Reviewed ' "$T/released.md" && [ "$(grep -c "^## .*$V" "$T/released.md")" = 1 ] &&
	ok "D4: git release keeps the text reviewed on DOCS" || fail "D4: $(cat "$T/released.md")"
