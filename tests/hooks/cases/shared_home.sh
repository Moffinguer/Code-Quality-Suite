#!/usr/bin/env bash
# Case: install.sh builds the shared home (7.2.0 platform/shared_home, SC1): ONE folder
# (~/.code-quality-suite/shared, QS_SHARED_HOME in tests) with the skills and agents, a manifest
# with sha256, read-only files, refreshed in place by a reinstall; QS_SHARED=0 skips it.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1
S="$T/shared-home"
export QS_SHARED_HOME="$S"
mkdir -p "$T/sh-a" && git init -q -b main "$T/sh-a"

# ---- default location: under HOME, a fixed path, not under QS_HOME
unset QS_SHARED_HOME
. "$SUITE/scripts/qs-shared.sh"
[ "$(qs_shared_home)" = "$HOME/.code-quality-suite/shared" ] && ok "default: ~/.code-quality-suite/shared" ||
	fail "default location is '$(qs_shared_home)'"
export QS_SHARED_HOME="$S"

# ---- install creates it
"$SUITE/install.sh" "$T/sh-a" >/dev/null 2>&1 || fail "install failed"
[ -f "$S/manifest.json" ] && [ -f "$S/.agents/skills/git-commands/SKILL.md" ] &&
	[ -f "$S/.claude/agents/developer.md" ] && [ -f "$S/.opencode/agents/developer.md" ] &&
	ok "created: skills, subagents, OpenCode agents, manifest" || fail "created: missing files"
V="$(tr -d '[:space:]' <"$SUITE/VERSION")"
grep -q "\"version\": \"$V\"" "$S/manifest.json" && ok "manifest: version" || fail "manifest: version"
rel=".claude/agents/developer.md"
sum="$(sha256sum "$S/$rel" 2>/dev/null | awk '{print $1}')"
[ -n "$sum" ] && grep -q "\"path\": \"$rel\", \"sha256\": \"$sum\"" "$S/manifest.json" &&
	ok "manifest: sha256 of a file matches" || fail "manifest: sha256 of $rel"
[ ! -e "$S/AGENTS.md" ] && [ ! -e "$S/.claude/settings.json" ] && [ ! -e "$S/knowledge" ] &&
	ok "not shared: AGENTS.md, settings.json, knowledge" || fail "a project file was shared"
! grep -rq '<SUITE>' "$S" && ok "<SUITE> is replaced" || fail "<SUITE> left in the shared home"

# ---- read-only for agents (skipped as root, which ignores the mode)
if [ "$(id -u)" != 0 ]; then
	{ echo x >>"$S/$rel"; } 2>/dev/null && fail "a shared file is writable" || ok "files are read-only"
fi

# ---- reinstall refreshes in place; a stale file goes away
touch "$S/stale" 2>/dev/null || { chmod u+w "$S" && touch "$S/stale"; }
"$SUITE/install.sh" "$T/sh-a" >/dev/null 2>&1 || fail "reinstall failed"
[ ! -e "$S/stale" ] && [ -f "$S/manifest.json" ] && ok "reinstall: refreshed, one folder" || fail "reinstall: not refreshed"
[ -z "$(ls -d "$S".tmp.* 2>/dev/null)" ] && ok "no temporary folder left" || fail "temporary folder left"

# ---- QS_SHARED=0 does not touch it
rm -rf "$S" 2>/dev/null || {
	chmod -R u+w "$S"
	rm -rf "$S"
}
QS_SHARED=0 "$SUITE/install.sh" "$T/sh-a" >/dev/null 2>&1 || fail "install with QS_SHARED=0 failed"
[ ! -e "$S" ] && ok "QS_SHARED=0: nothing created" || fail "QS_SHARED=0 created the home"
