#!/usr/bin/env bash
# ai-sync.sh - copy the shared skills (.agents/skills, read by Codex and OpenCode) into
# .claude/skills (Claude Code reads only that folder), and generate the OpenCode agents from the
# Claude Code subagents. why a copy: Git for Windows checks out symlinks as plain files unless
# core.symlinks is on.
#   ai-sync.sh [repo]
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
suite="$(cd "$here/.." && pwd)"
# shellcheck source=scripts/qs-common.sh
. "$here/qs-common.sh"
# shellcheck source=scripts/qs-link.sh
. "$here/qs-link.sh"
repo="${1:-$(git rev-parse --show-toplevel)}"
src="$repo/.agents/skills"
dst="$repo/.claude/skills"
[ -d "$src" ] || {
	echo "[ai-sync] no $src"
	exit 0
}
mkdir -p "$dst"
for d in "$src"/*/; do
	n="$(basename "$d")"
	rm -rf "${dst:?}/$n"
	cp -R "$d" "$dst/$n"
	chmod -R u+w "$dst/$n" # why: a skill linked from the read-only shared home copies read-only
done
for d in "$dst"/*/; do [ -d "$src/$(basename "$d")" ] || rm -rf "$d"; done # removed upstream
echo "[ai-sync] $(find "$src" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ') skill(s) synced to .claude/skills"

# OpenCode agents from the Claude Code subagents (one source: .claude/agents). The Claude model of
# each agent becomes a role of the gateway (opus -> role-lead, reviewer -> role-review, sonnet ->
# role-dev, haiku -> role-intern); its tools become OpenCode permissions (no Edit/Write: edit
# denied; no Bash: shell denied). OpenCode reads skills from .agents/skills and AGENTS.md itself.
# oc_bash_rules AGENT: print the OpenCode `permission.bash` entries (4-space indented YAML) of one
# agent: the git command matrix (role-scoped commands allowed to their roles, human-only ones
# denied to everyone) and the command lists of the Claude settings template: the GitHub allow list
# and every denied command. OpenCode applies the last matching pattern, so denies come last.
# AGENT is the file name without .md; analyst acts as the lead. No errors.
oc_bash_rules() {
	local me="$1" lead=deny confirm=deny c
	[ "$me" = analyst ] && lead=allow confirm=ask
	# rule PATTERN VERDICT: print one permission.bash entry of the OpenCode agent file.
	# Arguments: $1 command pattern; $2 the verdict (allow, ask or deny). Returns: 0. Errors: none.
	rule() { printf '    "%s": %s\n' "$1" "$2"; }
	rule "git checkpoint*" allow
	rule "git spike*" allow
	for c in "git intentos*" "git testing*" "git aceptar*" "git push*" "git integra*" \
		"git convertir-padre*" "git es*" "git np*" "git nr*" "git nv*"; do rule "$c" "$lead"; done
	rule "git refactor*" "$confirm"
	case "$me" in
	reviewer | qa) rule "git revision*" allow ;;
	developer)
		rule "git revision*" deny
		rule "git revision --aplicar*" allow
		;;
	*) rule "git revision*" "$lead" ;;
	esac
	case "$me" in
	qa) rule "git tests*" allow ;;
	*) rule "git tests*" "$lead" ;;
	esac
	case "$me" in
	external-worker) rule "git cuarentena*" allow ;;
	*) rule "git cuarentena*" "$lead" ;;
	esac
	# why last: the lists of the Claude settings template win over the matrix above.
	# OC_SETTINGS_RULES is read once at start-up.
	local verdict pattern
	while read -r verdict pattern; do
		if [ -n "$pattern" ]; then rule "$pattern" "$verdict"; fi
	done <<<"$OC_SETTINGS_RULES"
}

# oc_settings_rules: print "allow|deny <pattern>" for the Bash entries of the Claude settings
# template (ai-template/.claude/settings.json): every deny entry, and the allow entries that are
# GitHub commands (they start with "gh ", or name the gh-settings script, the configurar-github
# command or a publicar --completar/--main route). Bash(<command>:*) becomes "<command>*"; any other
# Bash(<pattern>) is kept as it is. Allow entries come first.
# Arguments: none. Output: one "<verdict> <pattern>" line per entry on stdout.
# Returns: 0; 1 with a message on stderr when python 3 is missing.
oc_settings_rules() {
	local py
	py="$(qs_python)" || {
		echo "[ai-sync] python 3 is needed to read the command permissions" >&2
		return 1
	}
	"$py" - "$suite/ai-template/.claude/settings.json" <<'PY'
import json
import re
import sys

ENTRY = re.compile(r"^Bash\((?P<cmd>.+?)(?P<prefix>:\*)?\)$")


def gh_related(cmd):
    """Tell whether a Claude Bash command is a GitHub command of the PG1 lists.

    Parameters: cmd, the command text inside Bash(...).
    Returns: True for gh commands and for the gh-settings, configurar-github and publicar routes.
    Errors: none.
    """
    return (cmd.startswith("gh ") or "gh-settings" in cmd or "configurar-github" in cmd
            or cmd.startswith("git publicar --completar") or cmd.startswith("git publicar --main"))


# why: on Windows print() ends lines with CR LF, and the CR became part of each rule (never matched)
sys.stdout.reconfigure(newline="\n")
with open(sys.argv[1], encoding="utf-8") as handle:
    perms = json.load(handle).get("permissions", {})
for verdict in ("allow", "deny"):
    for entry in perms.get(verdict, []):
        match = ENTRY.match(entry)
        if match and (verdict == "deny" or gh_related(match.group("cmd"))):
            print(verdict, match.group("cmd") + ("*" if match.group("prefix") else ""))
PY
}

agents="$repo/.claude/agents"
oc="$repo/.opencode/agents"
if [ -d "$agents" ] && [ -f "$repo/opencode.json" ]; then
	mkdir -p "$oc"
	OC_SETTINGS_RULES="$(oc_settings_rules)" || exit 1
	n=0
	for f in "$agents"/*.md; do
		[ -f "$f" ] || continue
		# why: an agent linked from the shared home brings its own OpenCode file (a link, or the
		# project's override): never write through that link nor replace the override
		[ -L "$f" ] && [ -e "$oc/$(basename "$f")" ] && continue
		# why: where links are not possible (Windows) that agent is a copy; an OpenCode file without the
		# generated mark was written by the project
		if [ -f "$oc/$(basename "$f")" ] && [ ! -L "$oc/$(basename "$f")" ] &&
			! grep -q '^# generated by scripts/ai-sync\.sh ' "$oc/$(basename "$f")"; then continue; fi
		[ -L "$oc/$(basename "$f")" ] && qs_unlink "$oc/$(basename "$f")"
		BASH_RULES="$(oc_bash_rules "$(basename "$f" .md)")" awk -v me="$(basename "$f" .md)" '
      NR == 1 && /^---/ { fm = 1; next }
      fm && /^---/ {
        fm = 0
        role = (model ~ /opus/) ? (me == "reviewer" ? "role-review" : "role-lead") \
             : (model ~ /sonnet/) ? "role-dev" : (model ~ /haiku/) ? "role-intern" : ""
        print "---"
        print "# generated by scripts/ai-sync.sh from .claude/agents/" me ".md: edit that file instead"
        print "description: " desc
        print "mode: subagent"
        if (role != "") print "model: litellm/" role
        if (tools != "") {
          print "permission:"
          if (tools !~ /Edit|Write/) print "  edit: deny"
          if (tools !~ /Bash/) print "  shell: deny"
          else { print "  bash:"; print ENVIRON["BASH_RULES"] }
        }
        print "---"
        next
      }
      fm && /^description:/ { desc = $0; sub(/^description:[ \t]*/, "", desc); next }
      fm && /^model:/ { model = $2; next }
      fm && /^tools:/ { tools = $0; next }
      fm { next }
      { print }' "$f" >"$oc/$(basename "$f")"
		n=$((n + 1))
	done
	for f in "$oc"/*.md; do [ -f "$agents/$(basename "$f")" ] || rm -f "$f"; done # removed upstream
	echo "[ai-sync] $n agent(s) generated in .opencode/agents (OpenCode, models via the gateway roles)"
fi
