#!/usr/bin/env bash
# Case publish_pr_forge: the provider-agnostic PR API (scripts/forge/pr.sh, github-pr.sh)
# against the FAKE gh (tests/hooks/fake-gh-forge; no real API, no token).
# Standalone: bash tests/hooks/cases/publish_pr_forge.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/bin"
cp "$SUITE/tests/hooks/fake-gh-forge" "$T/bin/gh"
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"
export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
: >"$GIT_CONFIG_GLOBAL"
mkdir -p "$HOME"
git init -q "$T/repo"
cd "$T/repo"
# shellcheck source=scripts/forge/pr.sh
. "$SUITE/scripts/forge/pr.sh"

# serve METHOD PATH JSON: store the fake's answer for METHOD PATH.
serve() {
	printf '%s' "$3" >"$FAKE_GH/resp/${1}_$(printf '%s' "$2" | tr '/?&=:' '_____')"
}
# rc CMD...: run CMD, print its return code (never aborts under set -e).
rc() {
	local r=0
	"$@" >/dev/null 2>&1 || r=$?
	echo "$r"
}

# --- no provider / no login -------------------------------------------------------------------
git remote add origin https://example.com/o/r.git
[ "$(rc qs_pr_state 7)" = 3 ] && [ "$(rc qs_pr_open h b t /dev/null)" = 3 ] &&
	[ "$(rc qs_pr_commit_merged abc develop)" = 3 ] && ok "publish_pr_forge: unknown host returns 3" || fail "publish_pr_forge: no provider code"
git remote set-url origin git@github.com:o/r.git
touch "$FAKE_GH/loggedout"
[ "$(rc qs_pr_state 7)" = 4 ] && [ "$(rc qs_pr_commit_pulls abc)" = 4 ] &&
	ok "publish_pr_forge: not logged in returns 4" || fail "publish_pr_forge: no login code"
rm "$FAKE_GH/loggedout"
QS_GH_BIN=no-such-gh
export QS_GH_BIN
[ "$(rc qs_pr_state 7)" = 4 ] && ok "publish_pr_forge: missing gh returns 4" || fail "publish_pr_forge: no cli code"
unset QS_GH_BIN

# --- open -------------------------------------------------------------------------------------
printf 'Body\n' >"$T/body.md"
serve GET 'repos/o/r/pulls?state=open&head=o:1.0.0/RELEASE&base=develop' '[]'
serve POST 'repos/o/r/pulls' '{"number": 7, "html_url": "https://github.com/o/r/pull/7"}'
out="$(qs_pr_open 1.0.0/RELEASE develop "chore(release): 1.0.0" "$T/body.md")"
[ "$out" = "7 https://github.com/o/r/pull/7" ] && ok "publish_pr_forge: open prints number and URL" || fail "publish_pr_forge: open: $out"
touch "$FAKE_GH/apierror"
[ "$(rc qs_pr_open x develop t "$T/body.md")" = 1 ] && ok "publish_pr_forge: open API error returns 1" || fail "publish_pr_forge: open error code"
rm "$FAKE_GH/apierror"

# --- state with checks ------------------------------------------------------------------------
serve GET 'repos/o/r/rules/branches/develop' '[]'
pr() { serve GET 'repos/o/r/pulls/7' "{\"state\": \"$1\", \"merged\": $2, \"head\": {\"sha\": \"aaa\"}, \"base\": {\"ref\": \"develop\"}, \"merge_commit_sha\": null}"; }
runs() { serve GET 'repos/o/r/commits/aaa/check-runs?per_page=100' "$1"; }
runs '{"check_runs": [{"name": "a", "status": "in_progress", "conclusion": null}]}'
pr open false
[ "$(qs_pr_state 7)" = "open aaa pending" ] && ok "publish_pr_forge: state open, checks pending" || fail "publish_pr_forge: state open"
runs '{"check_runs": [{"name": "a", "status": "completed", "conclusion": "success"}]}'
pr closed true
[ "$(qs_pr_state 7)" = "merged aaa green" ] && ok "publish_pr_forge: state merged, checks green" || fail "publish_pr_forge: state merged"
runs '{"check_runs": [{"name": "a", "status": "completed", "conclusion": "failure"}]}'
pr closed false
[ "$(qs_pr_state 7)" = "closed aaa red" ] && ok "publish_pr_forge: state closed, checks red" || fail "publish_pr_forge: state closed"
[ "$(rc qs_pr_state 404)" = 1 ] && ok "publish_pr_forge: unknown PR returns 1" || fail "publish_pr_forge: state unknown"

# --- pulls of a commit ------------------------------------------------------------------------
serve GET 'repos/o/r/commits/c1/pulls' '[{"number": 3, "state": "closed", "merged_at": null, "base": {"ref": "develop"}, "html_url": "u3"}, {"number": 4, "state": "closed", "merged_at": "2026-01-01T00:00:00Z", "base": {"ref": "main"}, "html_url": "u4"}, {"number": 5, "state": "open", "merged_at": null, "base": {"ref": "develop"}, "html_url": "u5"}]'
out="$(qs_pr_commit_pulls c1)"
[ "$out" = "$(printf '3 closed develop u3\n4 merged main u4\n5 open develop u5')" ] && ok "publish_pr_forge: commit pulls lists number, state, base, URL" || fail "publish_pr_forge: pulls: $out"
[ "$(qs_pr_commit_merged c1 main)" = 4 ] && qs_pr_commit_merged c1 main >/dev/null && ok "publish_pr_forge: merged into main: 0 and the number" || fail "publish_pr_forge: merged main"
[ "$(rc qs_pr_commit_merged c1 develop)" = 1 ] && ok "publish_pr_forge: not merged into develop: 1" || fail "publish_pr_forge: not merged"
serve GET 'repos/o/r/commits/c2/pulls' '[]'
[ "$(rc qs_pr_commit_merged c2 develop)" = 1 ] && ok "publish_pr_forge: no PR for the commit: 1" || fail "publish_pr_forge: no pulls"
[ "$(rc qs_pr_commit_merged c9 develop)" = 2 ] && ok "publish_pr_forge: unreadable answer: 2" || fail "publish_pr_forge: unreadable"
