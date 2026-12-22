#!/usr/bin/env bash
# Case: one update refreshes the shared home for every repository (7.2.0 platform/shared_update,
# SC3, SC6, SC7): a reinstall with a changed skill is seen by linked repos at once, a home that
# moved or vanished shows "broken" and --actualizar repairs it, an old copy the user never edited
# is an override until `--actualizar --reenlazar` links it again, an edited copy never is.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"
. "$SUITE/scripts/qs-common.sh"
. "$SUITE/scripts/qs-shared.sh"

export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1
S="$T/shared-update-home"
export QS_SHARED_HOME="$S"
R="$T/su-a"
mkdir -p "$R" && git init -q -b main "$R"
"$SUITE/install.sh" "$R" >/dev/null 2>&1 || fail "install failed"
bash "$SUITE/scripts/ai-init.sh" "$R" >/dev/null 2>&1 || fail "git ia failed"
# ia ARGUMENTS...: run git ia on the test repository. Output: its output and errors. Returns its status.
ia() { bash "$SUITE/scripts/ai-init.sh" "$@" "$R" 2>&1; }
[ -f "$S.history" ] && ok "history file written" || fail "no history file"

# ---- an old, unedited copy: simulate a repo in copy mode from the current shared version
skill=".agents/skills/quality-gate"
qs_unlink "$R/$skill"
cp -R "$S/$skill" "$R/$skill" && chmod -R u+w "$R/$skill"
# a new shared version: the home is rebuilt with a changed file (the suite pin is not re-copied)
chmod -R u+w "$S"
printf '\nnew line\n' >>"$S/$skill/SKILL.md"
sum_new="$(_qs_sha256 "$S/$skill/SKILL.md")"
printf '%s %s\n' "$skill/SKILL.md" "$sum_new" >>"$S.history"
[ "$(qs_shared_item_state "$R" "$skill")" = override ] && ok "old copy shows as override" || fail "old copy not override"
qs_shared_item_stale "$R" "$skill" && ok "old unedited copy is recognised" || fail "stale not recognised"

# ---- an edited copy is never taken for an old one
R2="$T/su-b"
mkdir -p "$R2" && git init -q -b main "$R2"
mkdir -p "$R2/$skill"
cp "$R/$skill/SKILL.md" "$R2/$skill/SKILL.md"
echo "my edit" >>"$R2/$skill/SKILL.md"
! qs_shared_item_stale "$R2" "$skill" && ok "edited copy is a real override" || fail "edited copy taken as old"

# ---- --actualizar alone keeps the override; --reenlazar links it again
ia --actualizar >/dev/null
[ "$(qs_link_state "$R/$skill")" = copy ] && ok "--actualizar keeps the override" || fail "--actualizar changed it"
ia --actualizar --reenlazar >/dev/null
st="$(qs_link_state "$R/$skill")"
case "$st" in symlink | junction | copy) ok "--reenlazar: $st" ;; *) fail "--reenlazar state '$st'" ;; esac
[ "$(qs_shared_item_state "$R" "$skill")" != override ] && ok "no longer an override" || fail "still an override"
cmp -s "$S/$skill/SKILL.md" "$R/$skill/SKILL.md" && ok "sees the new shared text" || fail "old text left"

# ---- reinstall refreshes the stale copies of every installed repository
qs_unlink "$R/$skill"
chmod -R u+w "$S"
cp -R "$S/$skill" "$R/$skill" && chmod -R u+w "$R/$skill"
out="$("$SUITE/install.sh" "$R" 2>&1)"
echo "$out" | grep -q 'repos refrescados' && ok "reinstall reports refreshed repos" || fail "no refresh message"
[ "$(qs_shared_item_state "$R" "$skill")" != override ] && ok "reinstall refreshed the old copy" || fail "reinstall left the copy"

# ---- the suite moved: --actualizar rewrites only the script folders and retires the old rows
old="/old/suite dir"
# agents_md FOLDER: print the sample AGENTS.md (BOM, CRLF) whose qs-run.sh lives under FOLDER.
# Arguments: $1 the suite folder. Returns 0.
agents_md() {
	printf '\357\273\277run \140bash %s/scripts/qs-run.sh <files>\140\r\nsee %s/docs and /mine/scripts/build.sh\r\n' \
		"$1" "$old"
}
agents_md "$old" >"$R/AGENTS.md"
row="Bash(bash $old/scripts/qs-run.sh:*)"
mine="Bash(bash ./scripts/qs-run.sh:*)"
sed -i.bak "s|\"allow\": \[|\"allow\": [\"$row\", \"$mine\", |" "$R/.claude/settings.json"
out="$(ia --actualizar)"
echo "$out" | grep -q '1 suite path(s) rewritten' && ok "summary reports the rewrite" || fail "summary: $out"
agents_md "$SUITE" | cmp -s - "$R/AGENTS.md" && ok "AGENTS.md: only the folder changed" ||
	fail "AGENTS.md changed wrongly"
grep -qF "$row" "$R/.claude/settings.json" && fail "old suite row left" || ok "old suite row retired"
grep -qF "$mine" "$R/.claude/settings.json" && ok "user row kept" || fail "user row lost"
ia --actualizar | grep -q 'rewritten' && fail "current path rewritten again" || ok "current path left alone"

# ---- renamed skills: the unedited old folder goes, an edited one stays with a note
chmod -R u+w "$S"
for n in nunca-parado salida-concisa; do
	mkdir -p "$R/.agents/skills/$n"
	printf 'old %s\r\n' "$n" >"$R/.agents/skills/$n/SKILL.md"
	printf '.agents/skills/%s/SKILL.md %s\n' "$n" "$(printf 'old %s\n' "$n" | _qs_sha256 /dev/stdin)" >>"$S.history"
done
echo "my edit" >>"$R/.agents/skills/salida-concisa/SKILL.md"
out="$(ia --actualizar)"
[ ! -e "$R/.agents/skills/nunca-parado" ] && [ ! -e "$R/.claude/skills/nunca-parado" ] &&
	ok "unedited old skill removed" || fail "old skill left: $out"
[ -f "$R/.agents/skills/salida-concisa/SKILL.md" ] && echo "$out" | grep -q 'kept .agents/skills/salida-concisa' &&
	ok "edited old skill kept with a note" || fail "edited old skill: $out"

# ---- the home moved or deleted: broken, then repaired
if ! _qs_win; then
	qs_shared_ready || fail "home not ready"
	mv "$S" "$S.gone"
	out="$(ia --estado)"
	echo "$out" | grep -Eq '^broken +\.claude/agents/developer\.md$' && ok "estado: broken after the move" || fail "estado after move: $out"
	mv "$S.gone" "$S"
	chmod -R u+w "$S"
	mkdir "$T/su-other" && cp -R "$S" "$T/su-other/shared"
	ln -sfn "$T/su-other/shared/.claude/agents/qa.md" "$R/.claude/agents/qa.md"
	ia --actualizar >/dev/null
	[ "$(readlink "$R/.claude/agents/qa.md")" = "$S/.claude/agents/qa.md" ] && ok "link to another home re-pointed" ||
		fail "link not re-pointed"
	# deleted home: broken links are dropped and the files come back as copies
	rm -rf "$S"
	ln -sfn "$S/.claude/agents/qa.md" "$R/.claude/agents/qa.md"
	out="$(ia --estado)"
	echo "$out" | grep -Eq '^broken +\.claude/agents/qa\.md$' && ok "estado: broken, home deleted" || fail "estado deleted: $out"
	ia --actualizar >/dev/null
	[ -f "$R/.claude/agents/qa.md" ] && [ ! -L "$R/.claude/agents/qa.md" ] && ok "--actualizar repairs it as a copy" ||
		fail "not repaired"
fi
