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
# a skill linked from the shared home, as git ia leaves it
echo /.agents/ >>.git/info/exclude
# shellcheck source=scripts/qs-common.sh
. "$SUITE/scripts/qs-common.sh"
# shellcheck source=scripts/qs-shared.sh
. "$SUITE/scripts/qs-shared.sh"
skill=.agents/skills/git-commands
qs_shared_link "$MAIN" "$skill" || fail "link the shared skill"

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
[ -f "$TASKS/one/$skill/SKILL.md" ] && [ "$(qs_link_state "$TASKS/one/$skill")" = "$(qs_link_state "$MAIN/$skill")" ] &&
	ok "copies: a shared skill is linked the same way" || fail "copies: shared skill"
[ -z "$(git -C "$TASKS/one" status --porcelain)" ] && ok "copies: clean after creation" || fail "copies: dirty: $(git -C "$TASKS/one" status --porcelain)"
pin="$(sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$TASKS/one/.git/hooks/quality-suite.env")"
# why: -ef, on Windows git prints C:/ paths where the shell says /tmp
[ "$(dirname "$pin")" -ef "$QS_HOME/suite" ] && ok "copies: hooks of a pinned suite" || fail "copies: not pinned: $pin"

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

# --- list ---------------------------------------------------------------------------------------
echo "mine" >"$TASKS/two/shared.txt"
echo "theirs" >shared.txt
echo "keep" >"$TASKS/two/knowledge/lessons/two.md"
out="$(git copia --lista)" || fail "lista: $out"
grep -q "^one " <<<"$out" && grep -q "branch $RF/b | who: the agent of two | unsaved 1 | unpushed 0" <<<"$out" &&
	grep -qF "shared: shared.txt (with two)" <<<"$out" && grep -qF "shared: shared.txt (with main)" <<<"$out" &&
	ok "lista: folders, state and shared files" || fail "lista: $out"
rm shared.txt

# --- removal ------------------------------------------------------------------------------------
case_refused "unsaved changes or untracked" git copia --borrar two
rm "$TASKS/two/shared.txt"
(cd "$TASKS/two" && case_commit c.py 'C = 1' "feat: add c")
case_refused "unpushed commits" git copia --borrar two
# why: a went into the ORIGINAL, so b has to take it before it can be pushed
(cd "$TASKS/two" && git subir >/dev/null 2>&1) || fail "subir c"
echo "d" >>"$TASKS/two/c.py"
git -C "$TASKS/two" stash push -q
case_refused "stashes" git copia --borrar two
git -C "$TASKS/two" stash drop -q
git -C "$TASKS/two" branch local-only
case_refused "is not on origin" git copia --borrar two
git -C "$TASKS/two" branch -q -D local-only
git copia --borrar two --force >/dev/null 2>&1 && fail "removal: a force option exists"
(cd "$TASKS/two" && case_refused "leave it first" git copia --borrar two)
[ -d "$TASKS/two/.git" ] && ok "removal: refused while work would be lost" || fail "removal: copy gone"
git copia --borrar two >/dev/null || fail "borrar two"
[ ! -e "$TASKS/two" ] && [ -f "$TASKS/.kept/two/knowledge/lessons/two.md" ] && [ -f knowledge/lessons/one.md ] &&
	! grep -q '/two$' "$QS_HOME/repos.list" && ok "removal: clean copy removed, edited AI files kept" ||
	fail "removal: leftovers"
rm -rf "$TASKS/one"
out="$(git copia --lista)" && grep -q "^one  missing" <<<"$out" && ok "lista: folder removed by hand" || fail "lista: $out"
[ -f "$(qs_shared_home)/$skill/SKILL.md" ] && ok "removal: the shared home is untouched" || fail "removal: shared home damaged"
git copia --borrar one >/dev/null || fail "borrar missing"
out="$(git copia --lista)" && grep -q "no copies" <<<"$out" && ok "lista: zero copies" || fail "lista: $out"
git copia --borrar one >/dev/null 2>&1 && fail "removal: unknown task accepted"
ok "removal: unknown task refused"

# --- a person in the main folder ----------------------------------------------------------------
out="$(git copia --lista)"
[ "$(git copia --persona)" = off ] && grep -q "who: one agent" <<<"$out" && ok "persona: off by default" ||
	fail "persona: default"
git copia four "$RF/b" >/dev/null 2>&1 || fail "copia four"
(cd "$TASKS/four" && git copia --persona on >/dev/null) || fail "persona on from a copy"
out="$(git copia --lista)"
[ "$(cat .git/quality-suite/persona)" = on ] && grep -q "who: a person" <<<"$out" &&
	ok "persona: on, kept in the git dir of the main folder" || fail "persona: on"
git copia --persona off >/dev/null && [ "$(git copia --persona)" = off ] && ok "persona: off again" || fail "persona: off"
git copia --persona maybe >/dev/null 2>&1 && fail "persona: any value accepted"
ok "persona: only on or off"
git copia --borrar four >/dev/null || fail "borrar four"
