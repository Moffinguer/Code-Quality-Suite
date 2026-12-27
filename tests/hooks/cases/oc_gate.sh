#!/usr/bin/env bash
# Case: git ia installs the OpenCode gate plugin pointing at the gate of the suite, and an update
# renews it (OG1-OG2).
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

P="$T/opencode gate"
plugin="$P/.opencode/plugins/qs-gate.js"
git init -q -b main "$P"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" "$P" >/dev/null 2>&1
grep -qF "const GATE = \"$SUITE/scripts/qs-run.sh\";" "$plugin" &&
	ok "OG1 plugin points at the gate of the suite" || fail "OG1 install"

echo old >"$plugin"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --actualizar "$P" >/dev/null 2>&1
grep -q 'id: "qs-gate"' "$plugin" &&
	ok "OG2 update renews the plugin" || fail "OG2 update"
