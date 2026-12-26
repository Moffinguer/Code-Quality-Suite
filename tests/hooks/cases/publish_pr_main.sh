#!/usr/bin/env bash
# Case publish_pr_main: git publicar --main (scripts/rama/publish-main.sh) against a bare origin
# and the FAKE gh (tests/hooks/fake-gh-forge; no real API, no token): push mode fast-forwards main
# to a tagged develop commit, pr mode opens a PR develop -> main, --completar fast-forwards only,
# and every refusal changes nothing.
# Standalone: bash tests/hooks/cases/publish_pr_main.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015,SC1091
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_pr_forge_setup
export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
: >"$GIT_CONFIG_GLOBAL"
mkdir -p "$HOME"
git config --global user.name t
git config --global user.email t@t
git config --global init.defaultBranch develop

DIR="$SUITE/scripts"
# die MESSAGE...: stand-in of the caller's die: print the message to stderr and exit 1.
die() { echo "die: $*" >&2 && exit 1; }
# say MESSAGE...: stand-in of the caller's say: print the message to stdout.
say() { echo "[rama] $*"; }
. "$SUITE/scripts/rama/publish-main.sh"
# why: the origin of the test is a bare folder; the forge layer must still see a GitHub remote
forge_url() { echo "git@github.com:o/r.git"; }

git init -q --bare "$T/origin.git"
git init -q "$T/repo"
cd "$T/repo"
git remote add origin "$T/origin.git"
# mk TAG: commit on the current branch, tag it when TAG is not empty.
mk() {
	git commit -q --allow-empty -m "c-$RANDOM"
	[ -z "${1:-}" ] || git tag -a -m "$1" "$1"
}
# rc ARGS...: run qs_publish_pr_main in a subshell, print its return code (output goes to $T/out).
rc() {
	local r=0
	(qs_publish_pr_main "$@") >"$T/out" 2>&1 || r=$?
	echo "$r"
}
# o_main: print the commit of main on the origin, or "none" when it has no main.
o_main() { git --git-dir="$T/origin.git" rev-parse -q --verify refs/heads/main || echo none; }

mk v1.0.0
mk v1.1.0
git push -q origin develop
git push -q origin "$(git rev-parse "v1.0.0^{commit}")":refs/heads/main
export QS_BR_MAIN=main QS_BR_MAINLINE=develop QS_BR_DELIVERY=push

# --- push mode ------------------------------------------------------------------------------
[ "$(rc v1.1.0)" = 0 ] && [ "$(o_main)" = "$(git rev-parse "v1.1.0^{commit}")" ] &&
	ok "publish_pr_main: push mode fast-forwards main to the tag" || fail "publish_pr_main: push ff: $(cat "$T/out")"
[ "$(rc v1.1.0)" = 0 ] && grep -q "nothing to do" "$T/out" && ok "publish_pr_main: main already at the tag is a no-op" || fail "publish_pr_main: no-op"
before="$(o_main)"
[ "$(rc nope)" != 0 ] && [ "$(o_main)" = "$before" ] && ok "publish_pr_main: a missing tag is refused" || fail "publish_pr_main: missing tag"
[ "$(rc v1.0.0)" != 0 ] && grep -q "fast-forward" "$T/out" && [ "$(o_main)" = "$before" ] &&
	ok "publish_pr_main: a non-ff move (older tag) is refused" || fail "publish_pr_main: non-ff"
git checkout -q -b side v1.0.0
mk v9.0.0
git checkout -q develop
[ "$(rc v9.0.0)" != 0 ] && grep -q "first-parent" "$T/out" && [ "$(o_main)" = "$before" ] &&
	ok "publish_pr_main: a tag outside the develop history is refused" || fail "publish_pr_main: side tag"

# --- pr mode ---------------------------------------------------------------------------------
export QS_BR_DELIVERY=pr
mk
git push -q origin develop
[ "$(rc)" != 0 ] && grep -q "no release tag\|moved past\|not on" "$T/out" && [ "$(o_main)" = "$before" ] &&
	ok "publish_pr_main: develop past the tag is refused (no PR)" || fail "publish_pr_main: past tag: $(cat "$T/out")"
[ ! -f "$FAKE_GH/calls.log" ] || ! grep -q '^POST' "$FAKE_GH/calls.log" && ok "publish_pr_main: no PR call was made" || fail "publish_pr_main: PR opened"
mk v2.0.0
git push -q origin develop
serve GET 'repos/o/r/pulls?state=open&head=o:develop&base=main' '[]'
serve POST 'repos/o/r/pulls' '{"number": 9, "html_url": "https://github.com/o/r/pull/9"}'
[ "$(rc v2.0.0)" = 0 ] && grep -q "pull/9" "$T/out" && grep -q '^POST repos/o/r/pulls' "$FAKE_GH/calls.log" && [ "$(o_main)" = "$before" ] &&
	ok "publish_pr_main: pr mode opens develop -> main and moves nothing" || fail "publish_pr_main: pr open: $(cat "$T/out")"
grep -q 'base=main' "$FAKE_GH/calls.log" && grep -q 'head=develop' "$FAKE_GH/calls.log" && ok "publish_pr_main: the PR is develop -> main" || fail "publish_pr_main: head/base"

# --- --completar ----------------------------------------------------------------------------
[ "$(rc --completar v2.0.0)" = 0 ] && [ "$(o_main)" = "$(git rev-parse "v2.0.0^{commit}")" ] &&
	ok "publish_pr_main: --completar fast-forwards main" || fail "publish_pr_main: completar: $(cat "$T/out")"
git reset -q --hard "$(git commit-tree "develop^{tree}" -p develop -p side -m link)"
git push -q origin develop
serve GET 'repos/o/r/pulls?state=open&head=o:develop&base=main' '[]'
[ "$(rc)" = 0 ] && grep -q "pull/9" "$T/out" && ! grep -q "v9.0.0" "$T/out" &&
	ok "publish_pr_main: a link commit on top is not work past the tag, a linked tag is not the newest" || fail "publish_pr_main: link: $(cat "$T/out")"
[ "$(rc --completar)" = 0 ] && [ "$(o_main)" = "$(git rev-parse develop)" ] && [ "$(rc)" = 0 ] && grep -q "already at the tag v2.0.0" "$T/out" &&
	ok "publish_pr_main: main follows the link commit on top of the tag" || fail "publish_pr_main: link top: $(cat "$T/out")"
git push -q -f origin "$(git commit-tree "develop^{tree}" -p "v1.0.0^{commit}" -m other):refs/heads/main"
git fetch -q origin
before="$(o_main)"
[ "$(rc --completar v2.0.0)" != 0 ] && [ "$(o_main)" = "$before" ] &&
	ok "publish_pr_main: --completar refuses a diverged main" || fail "publish_pr_main: completar non-ff"
