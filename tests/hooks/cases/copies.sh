#!/usr/bin/env bash
# Case: git copia makes one clone per task next to the main folder, with its own hooks from a
# pinned suite, the server as origin, the rules and AI files and no secret; commits and git integra
# work from a copy.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
MAIN="$CASE_REPO"
TASKS="$CASE_REPO-tasks"
RF=1.0.0/500
{ git np 1.0.0 && git np 500 && git nr a; } >/dev/null || fail "tree $RF"
git checkout -q "$RF/ORIGINAL" && git nr b >/dev/null || fail "nr b"
git checkout -q "$RF/ORIGINAL"

printf '%s\n' /AGENTS.md /knowledge/ /.claude/ .env '*.key' /build/ >>.git/info/exclude
mkdir -p knowledge/lessons .claude/agents config build
echo "# agents" >AGENTS.md
echo "# lesson" >knowledge/lessons/one.md
echo "TOKEN=1" >knowledge/server.key
echo "TOKEN=2" >.env
echo "TOKEN=3" >config/.env
echo '{"env":{"TOKEN":"4"}}' >.claude/settings.local.json
echo "# agent" >.claude/agents/mine.md
echo "out" >build/out.bin

# --- creation -----------------------------------------------------------------------------------
out="$(git copia one "$RF/a" 2>&1)" || fail "copia one: $out"
git copia two "$RF/b" >/dev/null 2>&1 || fail "copia two"
[ "$(git -C "$TASKS/one" branch --show-current)" = "$RF/a" ] &&
	[ "$(git -C "$TASKS/two" branch --show-current)" = "$RF/b" ] &&
	[ "$(git -C "$TASKS/one" for-each-ref --format='%(refname:short)' refs/heads)" = "$RF/a" ] &&
	ok "copies: each on its branch, no other local branch" || fail "copies: branches"
[ "$(git -C "$TASKS/one" remote get-url origin)" = "$(git remote get-url origin)" ] &&
	git -C "$TASKS/one" rev-parse -q --verify "refs/remotes/origin/$RF/b" >/dev/null &&
	ok "copies: origin is the server, its branches are fetched" || fail "copies: origin"
cmp -s .quality-rules.json "$TASKS/one/.quality-rules.json" && cmp -s AGENTS.md "$TASKS/one/AGENTS.md" &&
	cmp -s knowledge/lessons/one.md "$TASKS/one/knowledge/lessons/one.md" &&
	cmp -s .claude/agents/mine.md "$TASKS/one/.claude/agents/mine.md" &&
	ok "copies: rules file and AI files copied" || fail "copies: missing AI files"
[ ! -e "$TASKS/one/.env" ] && [ ! -e "$TASKS/one/config/.env" ] && [ ! -e "$TASKS/one/knowledge/server.key" ] &&
	[ ! -e "$TASKS/one/.claude/settings.local.json" ] && [ ! -e "$TASKS/one/build" ] &&
	ok "copies: no secret and no other ignored file" || fail "copies: a file that must stay was copied"
for f in .env config/ knowledge/server.key .claude/settings.local.json build/; do
	grep -qF "  $f" <<<"$out" || fail "copies: '$f' not named: $out"
done
ok "copies: what was left out is named"
[ -z "$(git -C "$TASKS/one" status --porcelain)" ] && ok "copies: clean after creation" || fail "copies: dirty: $(git -C "$TASKS/one" status --porcelain)"
pin="$(sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$TASKS/one/.git/hooks/quality-suite.env")"
case "$pin" in
"$QS_HOME"/suite/*) ok "copies: hooks of a pinned suite" ;;
*) fail "copies: not pinned: $pin" ;;
esac

# --- names --------------------------------------------------------------------------------------
for bad in ../x a/b .hidden 'a b' one; do
	if git copia "$bad" "$RF/a" >/dev/null 2>&1; then fail "names: '$bad' accepted"; fi
done
git copia three no/such/branch >/dev/null 2>&1 && fail "names: unknown branch accepted"
[ ! -e "$TASKS/three" ] && [ ! -e "$CASE_REPO-x" ] && ok "names: bad task, taken folder and unknown branch refused" ||
	fail "names: a folder was left behind"

# --- commits in both, integration from one ------------------------------------------------------
cd "$TASKS/one"
case_commit a.py 'A = 1' "feat: add a"
git push -q origin "$RF/a" 2>/dev/null || fail "push a"
cd "$TASKS/two"
case_commit b.py 'B = 1' "feat: add b"
git push -q origin "$RF/b" 2>/dev/null || fail "push b"
cd "$TASKS/one"
git integra -m "feat: integrate a" -m "why a" >/dev/null 2>&1 </dev/null || fail "integra from a copy"
[ "$(git ls-remote origin "refs/heads/$RF/ORIGINAL" | cut -f1)" = "$(git rev-parse HEAD)" ] &&
	[ "$(git rev-list --parents -n1 HEAD | awk '{ print NF - 1 }')" = 1 ] && [ -f a.py ] &&
	ok "integra: one squash commit from a copy, on origin" || fail "integra: not on origin"
cd "$MAIN"
