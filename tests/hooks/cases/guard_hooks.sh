#!/usr/bin/env bash
# Case: git ia installs the PreToolUse guard next to the project's own settings and it runs (GH1-GH3).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

P="$T/guard repo"
git init -q -b main "$P"
mkdir -p "$P/.claude"
cat >"$P/.claude/settings.json" <<'JSON'
{
  "model": "opus",
  "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "true"}]}]}
}
JSON
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
python3 - "$P/.claude/settings.json" "$T/guard.command" <<'PY' && ok "GH1 guard added once, own settings kept" || fail "GH1 merge"
import json, sys
d = json.load(open(sys.argv[1]))
rows = d["hooks"]["PreToolUse"]
ours = [r for r in rows if "qs-guard.sh" in json.dumps(r)]
assert d["model"] == "opus" and len(rows) == 2 and len(ours) == 1, rows
assert rows[0]["hooks"][0]["command"] == "true"
open(sys.argv[2], "w").write(ours[0]["hooks"][0]["command"])
PY

# guard TOOL_INPUT_JSON: run the installed hook command for one Bash call in $P.
# Arguments: $1 the command line (no quotes or backslashes). Return: the hook's exit status.
guard() {
	printf '{"tool_name":"Bash","cwd":"%s","tool_input":{"command":"%s"}}' "$P" "$1" |
		CLAUDE_PROJECT_DIR="$P" sh -c "$(cat "$T/guard.command")" >"$T/guard.out" 2>&1
}
guard "git status" && ok "GH2 an ordinary command passes" || fail "GH2 pass: $(cat "$T/guard.out")"
rc=0
guard "git push --force" || rc=$?
[ "$rc" = 2 ] && grep -q 'qs-guard: refused' "$T/guard.out" && ok "GH2 a forced push is refused" ||
	fail "GH2 refusal: $rc $(cat "$T/guard.out")"

# GH3: without Python the guard warns and lets the call pass
mkdir -p "$T/nopython"
rc=0
echo '{}' | PATH="$T/nopython" "$BASH" "$SUITE/ai-template/.claude/hooks/qs-guard.sh" >"$T/guard.out" 2>&1 || rc=$?
[ "$rc" = 0 ] && grep -q systemMessage "$T/guard.out" && ok "GH3 no Python: warns and passes" || fail "GH3: $rc"
