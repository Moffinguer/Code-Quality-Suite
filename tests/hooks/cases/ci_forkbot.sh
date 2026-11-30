#!/usr/bin/env bash
# Case ci_forkbot: scripts/flow-check/messages-fork.sh (fork and bot PR commits, G6 web commits).
# Standalone: bash tests/hooks/cases/ci_forkbot.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() {
	echo "FAIL: ci_forkbot: $*" >&2
	exit 1
}
ok() { echo "ok   ci_forkbot: $*"; }

export QUALITY_SUITE_DIR="$SUITE"
CLI="$SUITE/scripts/ci-flow-check.sh"

git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m "chore: root" --no-verify

# mk SUBJECT BODY [AUTHOR_EMAIL] [COMMITTER_NAME] [COMMITTER_EMAIL]: empty commit without hooks.
mk() {
	GIT_AUTHOR_EMAIL="${3:-t@example.com}" GIT_COMMITTER_NAME="${4:-tester}" \
		GIT_COMMITTER_EMAIL="${5:-t@example.com}" \
		git commit -q --no-verify --allow-empty -m "$1" -m "$2"
}
# run REF BEFORE: run the messages check on BEFORE..HEAD; sets out and rc.
run() {
	rc=0
	out="$(bash "$CLI" messages --ref "$1" --before "$2" --after HEAD 2>&1)" || rc=$?
}
none=$'Files:\n(none)'

# fork PR commit with a bad subject: notice, exit 0; the same commit outside a fork is an error
prev="$(git rev-parse HEAD)"
mk "just a message" "$none"
QS_PR_FORK=true run refs/heads/x "$prev"
[ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q "notice" && ok "fork: bad message is a notice" || fail "fork rc=$rc out=$out"
run refs/heads/x "$prev"
[ "$rc" = 1 ] && ok "same commit outside a fork is an error" || fail "non-fork rc=$rc"

# fork commit with an AI co-author: still an error
prev="$(git rev-parse HEAD)"
mk "feat: add thing" "$none"$'\n\nCo-Authored-By: Claude <noreply@anthropic.com>'
QS_PR_FORK=true run refs/heads/x "$prev"
# why: the G4 line function lives in messages-coauthor.sh (task mc_coauthor); judge it once present
if [ -f "$SUITE/scripts/flow-check/messages-coauthor.sh" ]; then
	[ "$rc" = 1 ] && printf '%s\n' "$out" | grep -qi "co-author" && ok "fork: AI co-author is an error" || fail "g4 rc=$rc out=$out"
else
	ok "fork: G4 skipped (messages-coauthor.sh not present)"
fi

# bot commit (bot author e-mail, no env): notice
prev="$(git rev-parse HEAD)"
mk "Bump foo from 1 to 2" "no files block" "49699333+dependabot[bot]@users.noreply.github.com"
run refs/heads/dependabot/x "$prev"
[ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q "notice" && ok "bot: message problems are notices" || fail "bot rc=$rc out=$out"

# web commit on a model branch: G6 notice; provider-merged release commit: none
prev="$(git rev-parse HEAD)"
mk "feat: web edit" "$none" t@example.com GitHub noreply@github.com
run refs/heads/8.0.0/ot/x "$prev"
[ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q "G6" && ok "web commit: G6 notice" || fail "g6 rc=$rc out=$out"
prev="$(git rev-parse HEAD)"
mk "chore(release): 8.0.0" "$none" t@example.com GitHub noreply@github.com
run refs/heads/8.0.0/ot/x "$prev"
printf '%s\n' "$out" | grep -q "G6" && fail "release commit got a notice: $out" || ok "provider-merged release commit: no G6 notice"

# adoption commit with Reviewed-by and a human co-author passes
prev="$(git rev-parse HEAD)"
mk "feat: adopt fork change" "Reviewed-by: Lead <lead@example.com>"$'\nCo-authored-by: Jane <jane@example.org>\n\n'"$none"
QS_PR_FORK=true run refs/heads/x "$prev"
[ "$rc" = 0 ] && ok "adoption commit passes" || fail "adoption rc=$rc out=$out"
