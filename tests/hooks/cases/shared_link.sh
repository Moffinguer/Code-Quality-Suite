#!/usr/bin/env bash
# Case: git ia links the skills and agents to the shared home (7.2.0 platform/shared_link, SC2,
# SC4, SC5, SC8): one link per skill folder and per agent file, an override is kept, --estado
# reports per item, ai-sync never writes through a link, QS_SHARED=0 keeps plain copies.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"
. "$SUITE/scripts/qs-common.sh"

export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1
S="$T/shared-link-home"
export QS_SHARED_HOME="$S"
R="$T/sl-a"
mkdir -p "$R" && git init -q -b main "$R"
"$SUITE/install.sh" "$R" >/dev/null 2>&1 || fail "install failed"
[ -f "$S/manifest.json" ] || fail "shared home not built"
# ia ARGUMENTS...: run git ia on the test repository. Output: its output and errors. Returns its status.
ia() { bash "$SUITE/scripts/ai-init.sh" "$@" "$R" 2>&1; }

# ---- links: one per skill folder and per agent file, never the whole folder
rm -rf "$R/.agents" "$R/.claude/agents" "$R/.claude/skills" "$R/.opencode"
mkdir -p "$R/.agents/skills/own-skill" "$R/.claude/agents"
echo mine >"$R/.agents/skills/own-skill/SKILL.md"
ia >/dev/null || fail "git ia failed"
st="$(qs_link_state "$R/.agents/skills/quality-gate")"
case "$st" in symlink | junction | copy) ok "skill folder: $st" ;; *) fail "skill state '$st'" ;; esac
if ! _qs_win; then
	[ -L "$R/.agents/skills/quality-gate" ] && [ -L "$R/.claude/agents/developer.md" ] &&
		[ -L "$R/.opencode/agents/developer.md" ] && ok "POSIX: symlinks for skill, agent, OpenCode agent" ||
		fail "expected symlinks"
fi
[ ! -L "$R/.agents/skills" ] && [ ! -L "$R/.claude/agents" ] && [ ! -L "$R/.agents" ] &&
	ok "never the whole folder" || fail "a whole folder was linked"
[ "$(cat "$R/.agents/skills/own-skill/SKILL.md")" = mine ] && ok "the project's own skill stays" ||
	fail "own skill touched"
[ -f "$R/.claude/skills/quality-gate/SKILL.md" ] && [ ! -L "$R/.claude/skills/quality-gate" ] &&
	ok "ai-sync still copies skills for Claude Code" || fail ".claude/skills copy"
[ -f "$S/.claude/agents/developer.md" ] && ! cmp -s /dev/null "$S/.opencode/agents/developer.md" &&
	ok "shared home intact after ai-sync" || fail "shared home damaged"

# ---- override: a real file where a link is expected is kept, also by --actualizar
if ! _qs_win; then rm -f "$R/.claude/agents/qa.md"; else rm -rf "$R/.claude/agents/qa.md"; fi
echo "my qa" >"$R/.claude/agents/qa.md"
ia --actualizar >/dev/null || fail "git ia --actualizar failed"
[ "$(cat "$R/.claude/agents/qa.md")" = "my qa" ] && ok "override kept by --actualizar" || fail "override overwritten"
[ "$(cat "$S/.claude/agents/qa.md" | head -1)" != "my qa" ] && ok "shared untouched by the override" || fail "shared written"

# ---- state report
out="$(ia --estado)"
echo "$out" | grep -Eq '^override +\.claude/agents/qa\.md$' && ok "estado: override" || fail "estado override: $out"
echo "$out" | grep -Eq '^(link|copy) +\.agents/skills/quality-gate$' && ok "estado: link/copy" || fail "estado link: $out"
rm -rf "$R/.claude/agents/intern.md"
if ! _qs_win; then ln -s "$T/nowhere" "$R/.claude/agents/intern.md"; fi
if ! _qs_win; then
	out="$(ia --estado)"
	echo "$out" | grep -Eq '^broken +\.claude/agents/intern\.md$' && ok "estado: broken" || fail "estado broken: $out"
	ia >/dev/null
	[ -L "$R/.claude/agents/intern.md" ] && [ -e "$R/.claude/agents/intern.md" ] && ok "a broken link is repaired" ||
		fail "broken link not repaired"
fi
rm -rf "$R/.claude/agents/reviewer.md" "$R/.opencode/agents/reviewer.md"
out="$(ia --estado)"
echo "$out" | grep -Eq '^missing +\.claude/agents/reviewer\.md$' && ok "estado: missing" || fail "estado missing"

# ---- ai-sync never writes through a link nor replaces an OpenCode override
ia >/dev/null
before="$(cat "$S/.opencode/agents/developer.md")"
bash "$SUITE/scripts/ai-sync.sh" "$R" >/dev/null 2>&1
[ "$(cat "$S/.opencode/agents/developer.md")" = "$before" ] && ok "ai-sync: shared file unchanged" || fail "ai-sync wrote the shared file"
rm -rf "$R/.opencode/agents/developer.md"
echo "oc mine" >"$R/.opencode/agents/developer.md"
bash "$SUITE/scripts/ai-sync.sh" "$R" >/dev/null 2>&1
[ "$(cat "$R/.opencode/agents/developer.md")" = "oc mine" ] && ok "ai-sync: OpenCode override kept" || fail "ai-sync overwrote the override"

# ---- QS_SHARED=0: plain copies, --estado says so
R2="$T/sl-b"
mkdir -p "$R2" && git init -q -b main "$R2"
QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" "$R2" >/dev/null 2>&1 || fail "git ia with QS_SHARED=0 failed"
[ -f "$R2/.agents/skills/quality-gate/SKILL.md" ] && [ ! -L "$R2/.agents/skills/quality-gate" ] &&
	[ ! -L "$R2/.claude/agents/developer.md" ] && ok "QS_SHARED=0: copies" || fail "QS_SHARED=0 linked"
out="$(QS_SHARED=0 bash "$SUITE/scripts/ai-init.sh" --estado "$R2" 2>&1)"
echo "$out" | grep -q 'plain copy' &&
	ok "QS_SHARED=0: --estado says copies" || fail "estado with QS_SHARED=0"
echo "oc mine" >"$R2/.opencode/agents/developer.md"
rm -f "$R2/.opencode/agents/qa.md"
QS_SHARED=0 bash "$SUITE/scripts/ai-sync.sh" "$R2" >/dev/null 2>&1
[ "$(cat "$R2/.opencode/agents/developer.md")" = "oc mine" ] && [ -s "$R2/.opencode/agents/qa.md" ] &&
	ok "ai-sync with copies: OpenCode override kept, missing agent generated" || fail "ai-sync with copies"
