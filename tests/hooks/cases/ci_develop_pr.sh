#!/usr/bin/env bash
# Case ci_develop_pr: scripts/flow-check/develop-pr.sh, HC4 pr part (a develop commit needs a
# merged pull request when delivery is pr), against a FAKE gh (tests/hooks/fake-gh-forge).
# Standalone: bash tests/hooks/cases/ci_develop_pr.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() {
	echo "FAIL: ci_develop_pr: $*" >&2
	exit 1
}
ok() { echo "ok   ci_develop_pr: $*"; }

CLI="$SUITE/scripts/ci-flow-check.sh"
export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/bin"
cp "$SUITE/tests/hooks/fake-gh-forge" "$T/bin/gh"
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"
export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
: >"$GIT_CONFIG_GLOBAL"
mkdir -p "$HOME"
git init -q -b develop "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git remote add origin git@github.com:o/r.git
export QS_BR_MAINLINE=develop

echo seed >f
git add -A
tree="$(git write-tree)"
base="$(git commit-tree "$tree" -m "chore: seed")"
c="$(git commit-tree "$tree" -p "$base" -m "chore(release): 1.0.0 (#7)" -m "Refs: 1.0.0/RELEASE -> develop")"
git tag -a 1.0.0 -m x "$c"
resp="$FAKE_GH/resp/GET_repos_o_r_commits_${c}_pulls"

# run MODE: run the develop check (with its pr part) as a develop push; sets rc and out
run() {
	out="$(QS_BR_DELIVERY="$1" bash "$CLI" develop --ref refs/heads/develop --before "$base" --after "$c" 2>&1)" && rc=0 || rc=$?
}

echo '[{"number": 7, "merged_at": "2026-01-01T00:00:00Z"}]' >"$resp"
run pr
[ "$rc" = 0 ] && ! grep -q "merged pull request" <<<"$out" && ok "merged pull request passes" || fail "merged rc=$rc out=$out"

echo '[{"number": 7, "merged_at": null}]' >"$resp"
run pr
[ "$rc" = 1 ] && grep -q "has no merged pull request" <<<"$out" && ok "unmerged pull request reported" || fail "unmerged rc=$rc out=$out"

echo '[]' >"$resp"
run pr
[ "$rc" = 1 ] && grep -q "has no merged pull request" <<<"$out" && ok "commit without pull request reported" || fail "nopr rc=$rc out=$out"

touch "$FAKE_GH/apierror"
run pr
[ "$rc" = 0 ] && grep -q "could not be read" <<<"$out" && ok "API error is a notice" || fail "apierror rc=$rc out=$out"
QS_CI_FORMAT=github run pr
grep -q '^::notice' <<<"$out" && ok "API error is a github notice" || fail "annotation out=$out"
rm "$FAKE_GH/apierror"

touch "$FAKE_GH/loggedout"
run pr
[ "$rc" = 0 ] && grep -q "could not be resolved" <<<"$out" && ok "no login is a notice" || fail "nologin rc=$rc out=$out"
rm "$FAKE_GH/loggedout"

echo '[]' >"$resp"
run push
[ "$rc" = 0 ] && ! grep -q "merged pull request" <<<"$out" && ok "delivery push checks nothing" || fail "push rc=$rc out=$out"

# a bug-row commit is asked too: without a merged pull request it is reported
echo more >g
git add g
bug="$(git commit-tree "$(git write-tree)" -p "$c" -m "docs(bugs): x" -m "Known-bug: 2026-01-01 x")"
echo '[]' >"$FAKE_GH/resp/GET_repos_o_r_commits_${bug}_pulls"
out="$(QS_BR_DELIVERY="pr" bash "$CLI" develop --ref refs/heads/develop --before "$c" --after "$bug" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "has no merged pull request" <<<"$out" && ok "bug-row commit without merged pull request reported" || fail "bugrow rc=$rc out=$out"
