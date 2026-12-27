#!/usr/bin/env bash
# Case: Claude Code permission lists and OpenCode per-agent permission.bash (PM1, PM2).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# PM1: the lists of ai-template/.claude/settings.json match the permissions table.
python3 - "$SUITE/ai-template/.claude/settings.json" <<'PY' && ok "PM1 settings.json lists match the table" || fail "PM1 settings.json lists"
import json, sys
p = json.load(open(sys.argv[1]))["permissions"]
want = {
    "allow": ["checkpoint", "revision", "tests", "spike"],
    "ask": ["intentos", "testing", "cuarentena", "aceptar", "refactor"],
    "deny": ["changelog --escribir", "migracion", "formatear", "elegir", "docs", "publicar", "combinar"],
}
for kind, cmds in want.items():
    for c in cmds:
        assert f"Bash(git {c}:*)" in p[kind], (kind, c)
assert "Bash(git changelog:*)" in p["allow"]
PY

# PM2: ai-sync.sh writes permission.bash per role.
R="$T/pm2"
mkdir -p "$R/.claude" "$R/.agents/skills/demo"
cp -R "$SUITE/ai-template/.claude/agents" "$R/.claude/agents"
echo '{}' >"$R/opencode.json"
bash "$SUITE/scripts/ai-sync.sh" "$R" >/dev/null
oc="$R/.opencode/agents"
# has ROLE PATTERN VALUE: check that the OpenCode copy of an agent has the permission row.
# Arguments: $1 agent name (file under $oc without .md), $2 command pattern of the row, $3 allow, ask
# or deny. Return: 0 when the exact row "    \"PATTERN\": VALUE" is in the file, 1 otherwise.
has() { grep -qxF -- "    \"$2\": $3" "$oc/$1.md"; }
has analyst "git aceptar*" ask && has analyst "git push*" ask && has analyst "git integra*" ask &&
	has analyst "git np*" allow && ok "PM2 lead asks before push, integra and aceptar" || fail "PM2 lead rows"
has analyst "git refactor*" ask && has developer "git refactor*" deny &&
	ok "PM2 git refactor asks the human" || fail "PM2 refactor rows"
has developer "git aceptar*" deny && has developer "git intentos*" deny &&
	ok "PM2 developer denies aceptar and intentos" || fail "PM2 developer rows"
has developer "git checkpoint*" allow && has developer "git revision --aplicar*" allow &&
	ok "PM2 developer allows checkpoint and revision --aplicar" || fail "PM2 developer allow"
has qa "git tests*" allow && has reviewer "git revision*" allow &&
	has external-worker "git cuarentena*" allow && ok "PM2 qa, reviewer, external-worker rows" || fail "PM2 role rows"
for a in developer qa reviewer external-worker analyst intern; do
	for c in "git release*" "git publicar*" "git combinar*" "git migracion*" "git push --no-verify*" "git push --force*" "git push -f*"; do
		has "$a" "$c" deny || fail "PM2 $a does not deny $c"
	done
done
ok "PM2 human-only commands denied to every role"

# PM3: git ia --actualizar merges settings.json: user rows and keys stay, suite rows are
# refreshed, rows the suite retired go away.
P="$T/pm3"
git init -q -b main "$P"
bash "$SUITE/scripts/ai-init.sh" "$P" >/dev/null 2>&1
python3 - "$P" <<'PY'
import json, sys
p = sys.argv[1] + "/.claude/settings.json"
d = json.load(open(p))
d["model"] = "opus"
d["permissions"]["allow"] += ["Bash(make test:*)", "Bash(git old-suite-row:*)"]
d["permissions"]["allow"].remove("Bash(git tests:*)")
d["permissions"]["deny"].append("Bash(rm -rf:*)")
json.dump(d, open(p, "w"))
# an older suite version shipped old-suite-row: record it as suite-owned
f = sys.argv[1] + "/.git/qs-settings-owned.json"
o = json.load(open(f))
o["permissions"]["allow"].append("Bash(git old-suite-row:*)")
json.dump(o, open(f, "w"))
PY
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
python3 - "$P/.claude/settings.json" <<'PY' && ok "PM3 --actualizar merges settings.json" || fail "PM3 merge"
import json, sys
d = json.load(open(sys.argv[1]))
a = d["permissions"]["allow"]
assert d["model"] == "opus"
assert "Bash(make test:*)" in a and "Bash(rm -rf:*)" in d["permissions"]["deny"]
assert "Bash(git old-suite-row:*)" not in a, "retired suite row stayed"
assert "Bash(git tests:*)" in a, "suite row not restored"
assert len(a) == len(set(a))
assert len(d["hooks"]["PostToolUse"]) == 1
PY

# PM3 in a linked worktree (.git is a file): fresh `git ia` and --actualizar both work.
git -C "$P" -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null \
	commit -q --allow-empty -m init || fail "PM3 fixture: commit"
git -C "$P" worktree add -q "$T/pm3wt" -b wt || fail "PM3 fixture: worktree add"
bash "$SUITE/scripts/ai-init.sh" "$T/pm3wt" >/dev/null 2>&1 && [ -f "$T/pm3wt/.claude/settings.json" ] &&
	bash "$SUITE/scripts/ai-init.sh" --actualizar "$T/pm3wt" >/dev/null 2>&1 &&
	ok "PM3 works in a linked worktree" || fail "PM3 worktree"

# PM3 reading: a BOM and // /* */ comments are accepted (BOM kept); invalid JSON only skips
# the settings step.
python3 - "$P/.claude/settings.json" <<'PY'
import sys
p = sys.argv[1]
open(p, "w", encoding="utf-8").write(
    '\ufeff// mine\n{"model": "x", /* c */ "permissions": {"allow": ["Bash(a://b:*)"]}}\n')
PY
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
head -c 3 "$P/.claude/settings.json" | od -An -tx1 | grep 'ef bb bf' >/dev/null && ok "PM3 BOM kept" || fail "PM3 BOM lost"
python3 - "$P/.claude/settings.json" <<'PY' && ok "PM3 comments accepted, rows kept" || fail "PM3 comments"
import json, sys
d = json.loads(open(sys.argv[1], encoding="utf-8-sig").read())
assert d["model"] == "x" and "Bash(a://b:*)" in d["permissions"]["allow"]
assert "Bash(git tests:*)" in d["permissions"]["allow"]
PY
printf '{ broken' >"$P/.claude/settings.json"
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1 &&
	[ "$(cat "$P/.claude/settings.json")" = "{ broken" ] && [ -f "$P/AGENTS.md" ] &&
	ok "PM3 invalid JSON skips only the settings step" || fail "PM3 invalid JSON"

# PM3 rows: a retired suite row that the user also had is kept (a deny row always); no
# duplicates.
python3 - "$SUITE/scripts/settings-merge.py" <<'PY' && ok "PM3 row ownership and dedupe" || fail "PM3 ownership"
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sm", sys.argv[1])
sm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sm)
tpl = {"permissions": {"allow": ["A"], "deny": ["D"]}}
# the user had A and D before the suite shipped them: not owned
r, mine = sm.merge(tpl, {"permissions": {"allow": ["A", "A", "U"], "deny": ["D"]}}, {})
assert r["permissions"]["allow"] == ["A", "U"] and mine["permissions"] == {}
# the suite later retires A and D: the user's A and D stay
r, _ = sm.merge({"permissions": {}}, r, mine)
assert r["permissions"]["allow"] == ["A", "U"] and r["permissions"]["deny"] == ["D"]
# a row the suite added is dropped when retired, but a deny row never
r, mine = sm.merge(tpl, {}, {})
assert mine["permissions"] == {"allow": ["A"], "deny": ["D"]}
r, _ = sm.merge({"permissions": {}}, r, mine)
assert "allow" not in r["permissions"] and r["permissions"]["deny"] == ["D"]
PY

# PM4: git ia gives opencode.json the lists of settings.json; an update keeps the project's rows and
# comments; a file that cannot be read stays as it is.
O="$T/pm4 opencode"
git init -q -b main "$O"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" "$O" >"$T/pm4.out" 2>&1
grep -qF '"git release*": "deny"' "$O/opencode.json" && grep -qF '".env": "deny"' "$O/opencode.json" &&
	grep -qF '"git integra*": "ask"' "$O/opencode.json" &&
	ok "PM4 git ia writes the permission lists" || fail "PM4 lists"
grep -qF "no 'Data class:'" "$T/pm4.out" && ok "PM4 warns without a data class" || fail "PM4 warning"
lead="$O/.opencode/agents/lead.md"
grep -qxF 'mode: primary' "$lead" && grep -qF 'delegate every step' "$lead" &&
	grep -qF 'load these skills: norms' "$O/.opencode/agents/developer.md" &&
	grep -qF 'git copia' "$O/.opencode/agents/developer.md" &&
	ok "PM4 lead agent, skills and own copy" || fail "PM4 agents"
missing=""
for f in "$SUITE"/ai-template/.opencode/plugins/*; do
	[ -f "$O/.opencode/plugins/$(basename "$f")" ] || missing="$missing $(basename "$f")"
done
[ -z "$missing" ] && ok "PM4 every plugin installed" || fail "PM4 plugins missing:$missing"

cp "$O/opencode.json" "$T/pm4.first"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$O" >/dev/null 2>&1
cmp -s "$O/opencode.json" "$T/pm4.first" && ok "PM4 a second merge changes nothing" || fail "PM4 not stable"

printf '{\n  // mine\n  "permission": {"bash": {"make*": "allow" /* why */}}\n}\n' >"$O/opencode.json"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$O" >/dev/null 2>&1
grep -qF '// mine' "$O/opencode.json" && grep -qF '"make*": "allow" /* why */' "$O/opencode.json" &&
	grep -qF '"git release*": "deny"' "$O/opencode.json" &&
	ok "PM4 comments and project rows kept" || fail "PM4 project rows"

printf '{ broken' >"$O/opencode.json"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$O" >/dev/null 2>&1 &&
	[ "$(cat "$O/opencode.json")" = "{ broken" ] &&
	ok "PM4 unreadable opencode.json left as it is" || fail "PM4 unreadable"

# PM5: a regulated project uses only role-local.
printf -- '- Name: x   Data class: regulated\n' >"$O/AGENTS.md"
printf '{"model": "litellm/role-lead"}\n' >"$O/opencode.json"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$O" >/dev/null 2>&1
grep -qF '"model": "litellm/role-local"' "$O/opencode.json" &&
	grep -qF '"small_model": "litellm/role-local"' "$O/opencode.json" &&
	[ "$(grep -h '^model:' "$O"/.opencode/agents/*.md | sort -u)" = "model: litellm/role-local" ] &&
	ok "PM5 regulated: every model is role-local" || fail "PM5 regulated"
