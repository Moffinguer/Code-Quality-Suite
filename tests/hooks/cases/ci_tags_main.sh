#!/usr/bin/env bash
# Case ci_tags_main: scripts/flow-check/tags-main.sh, G2 (main moves fast-forward to a
# release-tagged commit on develop's first-parent line; with delivery pr, a PR is required),
# on a throwaway repo and a FAKE gh (tests/hooks/fake-gh.sh; never the real GitHub API).
# Standalone: bash tests/hooks/cases/ci_tags_main.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_tags_main
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/bin"
cp "$SUITE/tests/hooks/fake-gh.sh" "$T/bin/gh"
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"
export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
: >"$GIT_CONFIG_GLOBAL"
mkdir -p "$HOME"
export QS_BR_TAG='{version}'
unset QS_BR_DELIVERY QS_BR_ENFORCE

git init -q -b develop "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git remote add origin git@github.com:o/r.git

# mk PARENT MSG: make a commit with commit-tree (no hook) on the current index; print its sha.
mk() {
	echo "$2" >f
	git add -A
	git commit-tree "$(git write-tree)" ${1:+-p "$1"} -m "chore: $2"
}
c1="$(mk "" one)"
c2="$(mk "$c1" two)"
c3="$(mk "$c2" three)"
side="$(mk "$c1" side)"
git update-ref refs/heads/develop "$c3"
git tag -a 1.0.0 -m x "$c2"
git tag -a 0.9.0 -m x "$side"
git update-ref refs/heads/main "$c1"
M=refs/heads/main

# run BEFORE AFTER: run the tags check on a push of main ($M) from BEFORE to AFTER; sets OUT
# (stdout and stderr) and RC (its exit code).
run() { OUT="$(bash "$CLI" tags --ref "$M" --before "$1" --after "$2" 2>&1)" && RC=0 || RC=$?; }

run "$c1" "$c2"
[ "$RC" = 0 ] && [ -z "$OUT" ] && ok "ff to a tagged develop commit passes" || fail "ff tagged rc=$RC out=$OUT"
bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags.sh"; . "$1/scripts/flow-check/tags-main.sh";
	fc_tags_main_local refs/heads/main "$2" "$3"; fc_status' _ "$SUITE" "$c1" "$c2" &&
	ok "local entry passes the same push" || fail "local ff tagged"

run "$c2" "$side"
[ "$RC" = 1 ] && grep -q "would not fast-forward" <<<"$OUT" && ok "non-ff refused" || fail "non-ff rc=$RC out=$OUT"
run "$c1" "$side"
[ "$RC" = 1 ] && grep -q "not on the first-parent line" <<<"$OUT" && ok "tagged commit off develop refused" ||
	fail "off-line rc=$RC out=$OUT"
run "$c2" "$c3"
[ "$RC" = 1 ] && grep -q "carries no release tag" <<<"$OUT" || fail "untagged rc=$RC out=$OUT"
git tag -a ot/1.0.0/x -m x "$c3"
run "$c2" "$c3"
[ "$RC" = 1 ] && grep -q "carries no release tag" <<<"$OUT" && ok "untagged target refused (ot/ tag is no release)" ||
	fail "untagged rc=$RC out=$OUT"

develop="$(git rev-parse develop)"
link="$(git commit-tree "$c2^{tree}" -p "$c2" -p "$side" -m link)"
git update-ref refs/heads/develop "$link"
run "$c2" "$link"
[ "$RC" = 0 ] && ok "a tag link on top of the release commit passes" || fail "link rc=$RC out=$OUT"
bad="$(git commit-tree "$c2^{tree}" -p "$c2" -p "$c3" -m link)"
git update-ref refs/heads/develop "$bad"
run "$c2" "$bad"
[ "$RC" = 1 ] && grep -q "carries no release tag" <<<"$OUT" && ok "a merge of an untagged commit is no link: refused" ||
	fail "bad link rc=$RC out=$OUT"
git update-ref refs/heads/develop "$develop"

bash "$CLI" tags --ref refs/heads/develop --before "$c1" --after "$side" >/dev/null 2>&1 &&
	ok "other branches ignored" || fail "other branch"
QS_BR_ENFORCE=off bash "$CLI" tags --ref "$M" --before "$c2" --after "$c3" >/dev/null 2>&1 &&
	ok "QS_BR_ENFORCE=off skips" || fail "enforce off"

# --- delivery pr: pull request association through the fake API ---
touch "$FAKE_GH/x"
pr="$FAKE_GH/resp/repos_o_r_commits_${c2}_pulls"
echo '[{"number":7,"base":{"ref":"main"}}]' >"$pr"
export QS_BR_DELIVERY=pr
run "$c1" "$c2"
[ "$RC" = 0 ] && ok "pr: commit in a PR into main passes" || fail "pr ok rc=$RC out=$OUT"
echo '[{"number":8,"base":{"ref":"develop"}}]' >"$pr"
export QS_BR_DELIVERY=pr
run "$c1" "$c2"
[ "$RC" = 1 ] && grep -q "no pull request into main" <<<"$OUT" && ok "pr: commit without a PR into main refused" ||
	fail "pr none rc=$RC out=$OUT"
rm "$pr"
export QS_BR_DELIVERY=pr
run "$c1" "$c2"
[ "$RC" = 0 ] && grep -q "notice" <<<"$OUT" && ok "pr: API without answer gives a notice" || fail "pr 404 rc=$RC out=$OUT"
touch "$FAKE_GH/loggedout"
export QS_BR_DELIVERY=pr
run "$c1" "$c2"
[ "$RC" = 0 ] && grep -q "notice" <<<"$OUT" && ok "pr: not logged in gives a notice" || fail "pr loggedout rc=$RC out=$OUT"
rm "$FAKE_GH/loggedout"
export QS_BR_DELIVERY=push
run "$c1" "$c2"
[ "$RC" = 0 ] && [ -z "$OUT" ] && ok "push delivery: no PR check" || fail "push rc=$RC out=$OUT"

# --- a repo without the mainline branch: G2 does not apply (first push of main passes) ---
unset QS_BR_DELIVERY
git init -q -b main "$T/m"
cd "$T/m"
git config user.email t@example.com
git config user.name tester
m1="$(mk "" only)"
git update-ref refs/heads/main "$m1"
run 0000000000000000000000000000000000000000 "$m1"
[ "$RC" = 0 ] && grep -q "G2 not applied" <<<"$OUT" && ok "main-only repo: first push of main passes with a notice" ||
	fail "main-only rc=$RC out=$OUT"
bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags.sh"; . "$1/scripts/flow-check/tags-main.sh";
	fc_tags_main_local refs/heads/main "" "$2"; fc_status' _ "$SUITE" "$m1" >/dev/null &&
	ok "main-only repo: local entry passes" || fail "main-only local"
