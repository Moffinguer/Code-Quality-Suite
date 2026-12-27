#!/usr/bin/env bash
# Case: git ia --actualizar keeps the .claude/settings.local.json that the TokenEconomizer plugin
# writes (the enabled plugin and the deny rows of the accepted tools) and its git exclude line.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1
P="$T/economizer-project"
git init -q -b main "$P" || fail "git init"
bash "$SUITE/scripts/ai-init.sh" "$P" >/dev/null 2>&1 || fail "git ia failed"

mkdir -p "$P/.claude"
cat >"$P/.claude/settings.local.json" <<'JSON'
{
  "enabledPlugins": {
    "tokeneconomizer@tokeneconomizer": true
  },
  "permissions": {
    "deny": [
      "CronCreate",
      "NotebookEdit"
    ]
  }
}
JSON
printf '%s\n' '# added by TokenEconomizer (per-user tool deny list)' '/.claude/settings.local.json' >>"$P/.git/info/exclude"
cp "$P/.claude/settings.local.json" "$T/economizer-settings"

# why: a removed suite file proves that the update really ran
[ -f "$P/.claude/settings.json" ] || fail "no settings.json after git ia"
rm "$P/.claude/settings.json"
bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1 || fail "git ia --actualizar failed"

if [ -f "$P/.claude/settings.json" ]; then ok "the update ran"; else fail "the update restored nothing"; fi
if cmp -s "$T/economizer-settings" "$P/.claude/settings.local.json"; then
	ok "settings.local.json is kept as the plugin wrote it"
else
	fail "settings.local.json changed"
fi
if grep -qx '/.claude/settings.local.json' "$P/.git/info/exclude"; then
	ok "the exclude line is kept"
else
	fail "the exclude line was lost"
fi
