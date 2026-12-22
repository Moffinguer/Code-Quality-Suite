#!/usr/bin/env bash
# Case ci_messages: scripts/flow-check/messages.sh (CI) against hooks/commit-msg on one fixture table.
# Standalone: bash tests/hooks/cases/ci_messages.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_messages
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

export QUALITY_SUITE_DIR="$SUITE"
CLI="$SUITE/scripts/ci-flow-check.sh"
. "$SUITE/scripts/commit-files-lib.sh"

git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git commit -q --allow-empty -m "chore: root" --no-verify
base="$(git rev-parse HEAD)"

n=0
# commit_with SUBJECT [FILES_MODE]: stage one new file and commit it with a message whose Files:
# block is "good" (matches the diff, default), "none", "missing" or "extra".
commit_with() {
	local subject="$1" mode="${2:-good}" block
	n=$((n + 1))
	printf 'x\n' >"f$n.txt"
	git add "f$n.txt"
	block="$(qs_files_block "$(git rev-parse HEAD)")"
	case "$mode" in
	missing) block="" ;;
	none) block=$'Files:\n(none)' ;;
	extra) block="$block"$'\nA other.txt' ;;
	status) block="${block/A /M }" ;;
	esac
	if [ -n "$block" ]; then
		git commit -q --no-verify -m "$subject" -m "$block"
	else
		git commit -q --no-verify -m "$subject"
	fi
}
# findings BEFORE: run the CI check on BEFORE..HEAD, print its output; rc ignored.
findings() { bash "$CLI" messages --ref t --before "$1" --after HEAD 2>&1 || true; }

commit_with "feat: good one"
out="$(findings "$base")"
[ -z "$out" ] && ok "valid message and Files: pass" || fail "valid message flagged: $out"

# shared fixture table: the hook and CI must agree on the verdict of each subject
while IFS='|' read -r want subject; do
	prev="$(git rev-parse HEAD)"
	commit_with "$subject"
	f="$T/msg"
	git log -1 --format=%B >"$f"
	rc=0
	QS_COMMIT_FILES=off bash "$SUITE/hooks/commit-msg" "$f" >/dev/null 2>&1 || rc=$?
	out="$(findings "$prev")"
	if [ "$want" = ok ]; then
		[ "$rc" = 0 ] && [ -z "$out" ] && ok "hook==CI accepts: $subject" || fail "accept '$subject' rc=$rc out=$out"
	else
		[ "$rc" != 0 ] && [ -n "$out" ] && ok "hook==CI refuses: $subject" || fail "refuse '$subject' rc=$rc out=$out"
	fi
done <<'TABLE'
ok|fix(parser): handle empty input
ok|feat!: drop the old flag
bad|just a message
bad|wip: unknown type
bad|feat: this subject is far longer than the fifty characters allowed
TABLE

# non-ASCII subject (written with printf so the file stays ASCII)
prev="$(git rev-parse HEAD)"
commit_with "$(printf 'feat: caf\303\251')"
out="$(findings "$prev")"
[ -n "$out" ] && ok "non-ASCII subject refused" || fail "non-ASCII subject accepted"

# Files: block problems
for mode in missing extra status; do
	prev="$(git rev-parse HEAD)"
	commit_with "feat: files $mode" "$mode"
	out="$(findings "$prev")"
	printf '%s\n' "$out" | grep -q "Files:" && ok "Files: $mode reported" || fail "Files: $mode not reported: $out"
done

# (none) is right for an empty commit and wrong for a commit that changes files
prev="$(git rev-parse HEAD)"
git commit -q --no-verify --allow-empty -m "chore: empty" -m "$(printf 'Files:\n(none)')"
out="$(findings "$prev")"
[ -z "$out" ] && ok "(none) on an empty commit passes" || fail "(none) empty flagged: $out"
prev="$(git rev-parse HEAD)"
commit_with "feat: none wrong" none
out="$(findings "$prev")"
[ -n "$out" ] && ok "(none) on a commit with files refused" || fail "(none) accepted for a diff"

# rename and a quoted non-ASCII path
prev="$(git rev-parse HEAD)"
git mv f1.txt "$(printf 'r\303\261 1.txt')"
block="$(qs_files_block "$(git rev-parse HEAD)")"
git commit -q --no-verify -m "refactor: rename file" -m "$block"
printf '%s\n' "$block" | grep -q '^R ' && ok "rename rendered as R" || fail "rename block: $block"
out="$(findings "$prev")"
[ -z "$out" ] && ok "rename and quoted non-ASCII path pass" || fail "rename flagged: $out"
