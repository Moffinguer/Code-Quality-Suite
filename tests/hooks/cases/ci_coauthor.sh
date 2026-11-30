#!/usr/bin/env bash
# Case ci_coauthor: scripts/flow-check/messages-coauthor.sh (G4 AI co-author, G5 fixup on shared branches).
# Standalone: bash tests/hooks/cases/ci_coauthor.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() {
	echo "FAIL: ci_coauthor: $*" >&2
	exit 1
}
ok() { echo "ok   ci_coauthor: $*"; }

export QUALITY_SUITE_DIR="$SUITE"
CLI="$SUITE/scripts/ci-flow-check.sh"

git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m "chore: root" --no-verify
base="$(git rev-parse HEAD)"

# commit_msg SUBJECT [BODY]: an empty commit with that message, made without hooks.
commit_msg() {
	if [ -n "${2:-}" ]; then
		git commit -q --no-verify --allow-empty -m "$1" -m "$2"
	else
		git commit -q --no-verify --allow-empty -m "$1"
	fi
}
# hook_rc MESSAGE: exit code of hooks/commit-msg on that message.
hook_rc() {
	local f="$T/msg" rc=0
	printf '%s\n' "$1" >"$f"
	QS_COMMIT_FILES=off bash "$SUITE/hooks/commit-msg" "$f" >/dev/null 2>&1 || rc=$?
	echo "$rc"
}
# run REF BEFORE: the messages check of BEFORE..HEAD for the ref REF.
run() { bash "$CLI" messages --ref "$1" --before "$2" --after HEAD 2>&1 || true; }

# G4 in the hook
for tr in 'Co-Authored-By: Claude Sonnet <noreply@anthropic.com>' \
	'co-authored-by: Someone <bot@anthropic.com>' \
	'CO-AUTHORED-BY: GPT-4 <x@example.com>' \
	'Co-Authored-By: Copilot <copilot@github.com>' \
	'Generated with Claude Code' \
	'generated with [Some Tool](https://example.com)'; do
	[ "$(hook_rc "$(printf 'feat: add x\n\nwhy\n\n%s' "$tr")")" != 0 ] && ok "hook refuses: $tr" || fail "hook accepted: $tr"
done
[ "$(hook_rc "$(printf 'feat: add x\n\nwhy\n\nCo-Authored-By: Ana Perez <ana@example.com>')")" = 0 ] &&
	ok "hook accepts a human co-author" || fail "human co-author refused"
[ "$(hook_rc "$(printf 'fixup! feat: add x\n\nCo-Authored-By: Claude <noreply@anthropic.com>')")" != 0 ] &&
	ok "hook refuses an AI trailer on a fixup too" || fail "fixup with AI trailer accepted"

# G4 in CI (through the hook)
commit_msg "feat: ai trailer" "Co-Authored-By: Claude <noreply@anthropic.com>"
out="$(run t "$base")"
printf '%s\n' "$out" | grep -qi "credits an AI model" && ok "CI reports the Claude trailer" || fail "CI missed it: $out"
prev="$(git rev-parse HEAD)"
commit_msg "feat: human trailer" "Co-Authored-By: Ana Perez <ana@example.com>"
out="$(run t "$prev" | grep -i "AI model" || true)"
[ -z "$out" ] && ok "CI accepts a human co-author" || fail "human co-author flagged: $out"

# G5: fixup! on shared branches is refused, on a final it is allowed
prev="$(git rev-parse HEAD)"
git commit -q --no-verify --allow-empty -m "fixup! feat: human trailer"
out="$(run 8.0.0/github/ORIGINAL "$prev")"
printf '%s\n' "$out" | grep -q "shared branch" && ok "fixup refused on an ORIGINAL" || fail "fixup on ORIGINAL: $out"
for b in refs/heads/develop main; do
	out="$(run "$b" "$prev")"
	printf '%s\n' "$out" | grep -q "shared branch" && ok "fixup refused on $b" || fail "fixup on $b: $out"
done
out="$(run 8.0.0/github/flow_checks/final "$prev" | grep "shared branch" || true)"
[ -z "$out" ] && ok "fixup allowed on a final branch" || fail "fixup on a final flagged: $out"
for s in "squash! feat: x" "amend! feat: x"; do
	prev="$(git rev-parse HEAD)"
	git commit -q --no-verify --allow-empty -m "$s"
	out="$(run 8.0.0/ORIGINAL "$prev")"
	printf '%s\n' "$out" | grep -q "shared branch" && ok "'$s' refused on an ORIGINAL" || fail "'$s': $out"
done

# pre-push entry
# shellcheck source=/dev/null
. "$SUITE/scripts/flow-check-lib.sh"
# shellcheck source=/dev/null
. "$SUITE/scripts/flow-check/messages-coauthor.sh"
new="$(git rev-parse HEAD)"
fc_messages_coauthor_local refs/heads/8.0.0/ORIGINAL "$prev" "$new" >"$T/o1"
grep -q "shared branch" "$T/o1" && ok "pre-push entry refuses on an ORIGINAL" || fail "pre-push entry silent"
fc_messages_coauthor_local refs/heads/8.0.0/x/final "$prev" "$new" >"$T/o2"
[ ! -s "$T/o2" ] && ok "pre-push entry allows a final" || fail "pre-push entry flagged a final"
fc_messages_coauthor_local refs/tags/v1 "$prev" "$new" >"$T/o3"
[ ! -s "$T/o3" ] && ok "pre-push entry skips tags" || fail "pre-push entry flagged a tag"

# custom list from the policy variable (replaces the default list)
export QS_COMMIT_FORBIDDEN_COAUTHORS='Robo*|*@bots.example.org'
fc_coauthor_forbidden_line 'Co-Authored-By: ROBO Helper <r@example.com>' && ok "custom name glob refused" || fail "custom name glob accepted"
fc_coauthor_forbidden_line 'Co-authored-by: Pat <pat@Bots.Example.org>' && ok "custom e-mail glob refused" || fail "custom e-mail glob accepted"
if fc_coauthor_forbidden_line 'Co-Authored-By: Claude <noreply@anthropic.com>'; then fail "default entry still active"; else ok "custom list replaces the default"; fi
fc_coauthor_forbidden_line 'Generated with a tool' && ok "Generated with stays forbidden" || fail "Generated with accepted"
unset QS_COMMIT_FORBIDDEN_COAUTHORS
# the hook reads the policy through policy.env (the engine writes it), not the caller's environment
mkdir -p .git/quality-suite
printf "QS_COMMIT_FORBIDDEN_COAUTHORS='Robo*|*@bots.example.org'\n" >.git/quality-suite/policy.env
[ "$(hook_rc "$(printf 'feat: add x\n\nwhy\n\nCo-Authored-By: R <a@bots.example.org>')")" != 0 ] &&
	ok "hook uses the policy list" || fail "hook ignored the policy list"
[ "$(hook_rc "$(printf 'feat: add x\n\nwhy\n\nCo-Authored-By: C <noreply@anthropic.com>')")" = 0 ] &&
	ok "hook list replaces the default" || fail "default list still active in the hook"
rm -f .git/quality-suite/policy.env
fc_coauthor_forbidden_line 'Co-Authored-By: X <x@openai.com>' && ok "default e-mail glob refused when unset" || fail "default list missing"
