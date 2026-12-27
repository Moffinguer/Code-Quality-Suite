#!/usr/bin/env bash
# Case: git ia installs the OpenCode guard plugin pointing at the suite, copies no Claude hook and
# keeps the project's own opencode.json (GO1-GO2).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

P="$T/opencode guard"
plugin="$P/.opencode/plugins/qs-guard.js"
git init -q -b main "$P"
echo '{"model": "mine"}' >"$P/opencode.json"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" "$P" >/dev/null 2>&1
grep -qF "const GUARD = \"$SUITE/ai-template/.claude/hooks/qs-guard.sh\";" "$plugin" &&
	[ -z "$(ls "$P/.claude/hooks" 2>/dev/null)" ] &&
	ok "GO1 plugin points at the suite, no hook file copied" || fail "GO1 install"

echo old >"$plugin"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
grep -q 'id: "qs-guard"' "$plugin" && [ "$(cat "$P/opencode.json")" = '{"model": "mine"}' ] &&
	ok "GO2 update renews the plugin and keeps opencode.json" || fail "GO2 update"
