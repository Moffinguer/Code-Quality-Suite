#!/usr/bin/env bash
# ai-init.sh - git ia: add the AI working files to a repository: AGENTS.md (+ CLAUDE.md, GEMINI.md),
# shared skills (with the manual of the git commands), Claude Code and OpenCode subagents, the
# quality-gate and guard hooks (run from the suite folder), the OpenCode guard plugin, and the
# knowledge map. <SUITE> becomes this suite's path.
#   ai-init.sh [--actualizar [--reenlazar] | --estado] [repo]
# --reenlazar turns an old copy you never edited (it matches an earlier shared version in the
# manifest history) back into a link; a copy that differs from every shared version stays an override.
# With the shared home (~/.code-quality-suite/shared, built by install.sh) every skill folder and
# every agent file is a LINK to it (a copy where links are not possible); QS_SHARED=0 keeps plain
# copies. A real file or folder where a link is expected is your override: never overwritten.
# --estado prints per item: link | copy | override | broken | missing.
# The files stay OUT of the repository: a managed .gitignore block lists them (and the personal
# .quality-rules.json), and any of them already committed is taken out of the index (the files
# stay on disk; commit afterwards). Existing files are kept; --actualizar rewrites the suite's own
# files (skills, subagents), merges its rows into .claude/settings.json and opencode.json (yours
# stay), and in AGENTS.md rewrites only the folder of the suite's own scripts. It never touches
# CLAUDE.md, GEMINI.md, knowledge/ or dev_documents/, which are yours (the dev_documents/ templates
# are added only when missing). The permissions of opencode.json are the lists of the Claude
# settings template; in a regulated project its models become role-local.
set -euo pipefail
SUITE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/qs-common.sh
. "$SUITE/scripts/qs-common.sh"
update=0 estado=0 relink=0 target=""
for a in "$@"; do
	case "$a" in
	--actualizar | --update) update=1 ;;
	--reenlazar | --relink) relink=1 ;;
	--estado | --status) estado=1 ;;
	-h | --help)
		sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	-*)
		echo "[ia] unknown option '$a' (--actualizar)" >&2
		exit 2
		;;
	*) target="$a" ;;
	esac
done
repo="$(cd "${target:-.}" && git rev-parse --show-toplevel)"
tpl="$SUITE/ai-template"
added=0 kept=0 updated=0
. "$SUITE/scripts/qs-shared.sh"
shared=0
if qs_shared_ready; then shared=1; fi
if [ "$estado" = 1 ]; then
	if [ "$shared" = 0 ] && [ "${QS_SHARED:-1}" != 0 ]; then
		# shared home moved or deleted: report the links that now point nowhere
		for rel in "$repo"/.agents/skills/* "$repo"/.claude/agents/*.md "$repo"/.opencode/agents/*.md; do
			if [ "$(qs_link_state "$rel")" = broken ]; then printf '%-9s %s\n' broken "${rel#"$repo"/}"; fi
		done
	fi
	if [ "$shared" = 0 ]; then
		echo "[ia] no shared home in use (QS_SHARED=0 or $(qs_shared_home) not built): every file is a plain copy"
		exit 0
	fi
	while IFS= read -r rel; do
		printf '%-9s %s\n' "$(qs_shared_item_state "$repo" "$rel")" "$rel"
	done < <(qs_shared_items)
	exit 0
fi
# covered REL: tell whether a template file is provided by a shared item (so it is not copied).
# Arguments: $1 path relative to the template root. Returns 0 when the shared home has it.
covered() {
	local key
	[ "$shared" = 1 ] || return 1
	case "$1" in
	.agents/skills/*) key=".agents/skills/$(echo "${1#.agents/skills/}" | cut -d/ -f1)" ;;
	.claude/agents/* | .opencode/agents/*) key="$1" ;;
	*) return 1 ;;
	esac
	[ -e "$(qs_shared_home)/$key" ]
}
# link every shared item: missing or broken ones are linked; copies are re-linked on --actualizar;
# links and overrides stay as they are
if [ "$shared" = 1 ]; then
	while IFS= read -r rel; do
		case "$(qs_shared_item_state "$repo" "$rel")" in
		missing | broken)
			qs_shared_link "$repo" "$rel" && added=$((added + 1))
			;;
		copy)
			if [ "$update" = 1 ]; then
				qs_shared_link "$repo" "$rel" && updated=$((updated + 1))
			else kept=$((kept + 1)); fi
			;;
		link)
			# a link to another home (the home moved): point it at the current one
			if [ "$update" = 1 ] && [ -L "$repo/$rel" ] && [ "$(readlink "$repo/$rel")" != "$(qs_shared_home)/$rel" ]; then
				qs_shared_link "$repo" "$rel" && updated=$((updated + 1))
			else kept=$((kept + 1)); fi
			;;
		override)
			if [ "$relink" = 1 ] && qs_shared_item_stale "$repo" "$rel"; then
				qs_shared_link "$repo" "$rel" && updated=$((updated + 1))
			else kept=$((kept + 1)); fi
			;;
		*) kept=$((kept + 1)) ;;
		esac
	done < <(qs_shared_items)
else
	# no shared home (moved, deleted or QS_SHARED=0): a dangling link would make the copy below
	# write through it, so drop it first; the item is then restored as a plain copy
	for rel in "$repo"/.agents/skills/* "$repo"/.claude/agents/*.md "$repo"/.opencode/agents/*.md; do
		if [ "$(qs_link_state "$rel")" = broken ]; then
			qs_unlink "$rel"
			updated=$((updated + 1))
		fi
	done
fi
# yours - tell whether a template file belongs to the project (never rewritten by --actualizar).
# Arguments: $1 path relative to the template root. Returns 0 when it is the project's own file.
yours() {
	case "$1" in AGENTS.md | CLAUDE.md | GEMINI.md | opencode.json | knowledge/* | dev_documents/*) return 0 ;; esac
	return 1
}
# merge_settings TEMPLATE DEST: merge the suite's settings.json rows into DEST (created when
# missing), keeping the project's own keys and rows. The list of rows the suite installed lives in
# the common git dir, so every worktree of the repository shares it. A settings file that cannot
# be read only skips this step (settings-merge.py warns and exits 0).
merge_settings() {
	local tmp common py
	common="$(cd "$repo" && cd "$(git rev-parse --git-common-dir)" && pwd)"
	tmp="$(mktemp)"
	sed "s|<SUITE>|${SUITE//|/\\|}|g" "$1" >"$tmp"
	if py="$(qs_python)"; then
		"$py" "$SUITE/scripts/settings-merge.py" "$tmp" "$2" "$common/qs-settings-owned.json" || true
	else
		echo "[ia] WARN: no Python 3 found (python3, python, py); $2 could not be merged" >&2
	fi
	rm -f "$tmp"
}
# oc_merge: add the permission rows of the suite to the project's opencode.json and, when the
# project is regulated, put its models on role-local. Arguments: none. Returns: 0. A file that
# cannot be read, or a missing Python 3, only skips this step with a warning.
oc_merge() {
	local tmp common py
	if ! py="$(qs_python)"; then
		echo "[ia] WARN: no Python 3 found (python3, python, py); opencode.json has no permissions" >&2
		return 0
	fi
	common="$(cd "$repo" && cd "$(git rev-parse --git-common-dir)" && pwd)"
	tmp="$(mktemp)"
	sed "s|<SUITE>|${SUITE//|/\\|}|g" "$tpl/.claude/settings.json" >"$tmp"
	"$py" "$SUITE/scripts/opencode-merge.py" merge "$tmp" "$repo/opencode.json" \
		"$common/qs-opencode-owned.json" "$data_class" || true
	rm -f "$tmp"
}
new_opencode=0
[ -e "$repo/opencode.json" ] || new_opencode=1
while IFS= read -r -d '' f; do
	rel="${f#"$tpl"/}"
	dst="$repo/$rel"
	if covered "$rel"; then continue; fi
	# why: settings.json runs the hooks from the suite folder, a copy in the project is never used
	case "$rel" in .claude/hooks/*) continue ;; esac
	if [ -e "$dst" ]; then
		if [ "$update" = 1 ] && [ "$rel" = ".claude/settings.json" ]; then
			before="$(cat "$dst")"
			merge_settings "$f" "$dst"
			[ "$before" = "$(cat "$dst")" ] || updated=$((updated + 1))
		elif [ "$update" = 1 ] && ! yours "$rel"; then
			new="$(sed "s|<SUITE>|${SUITE//|/\\|}|g" "$f")"
			if [ "$new" != "$(cat "$dst")" ]; then
				printf '%s\n' "$new" >"$dst"
				updated=$((updated + 1))
			fi
		else
			kept=$((kept + 1))
			[ "$update" = 1 ] || echo "[ia] kept existing $rel"
		fi
		continue
	fi
	mkdir -p "$(dirname "$dst")"
	if [ "$rel" = ".claude/settings.json" ]; then
		merge_settings "$f" "$dst"
	else
		sed "s|<SUITE>|${SUITE//|/\\|}|g" "$f" >"$dst"
	fi
	added=$((added + 1))
done < <(find "$tpl" -type f -print0)

data_class="unset"
if py="$(qs_python)"; then
	data_class="$("$py" "$SUITE/scripts/opencode-merge.py" data-class "$repo/AGENTS.md")" || data_class="unset"
fi
if [ "$new_opencode" = 1 ] || [ "$update" = 1 ] || [ "$data_class" = regulated ]; then
	before="$(cat "$repo/opencode.json")"
	oc_merge
	if [ "$new_opencode" = 0 ] && [ "$before" != "$(cat "$repo/opencode.json")" ]; then
		updated=$((updated + 1))
	fi
fi
[ "$data_class" != "unset" ] ||
	echo "[ia] WARN: AGENTS.md has no 'Data class:' (public, internal or regulated). Fill it in and run git ia --actualizar." >&2

agents_note="AGENTS.md"
if [ "$update" = 1 ] && [ -f "$repo/AGENTS.md" ] && py="$(qs_python)"; then
	# why stdin: Git Bash would turn a path argument into another spelling of the suite folder
	n="$(printf '%s' "$SUITE" | "$py" "$SUITE/scripts/settings-merge.py" --repath "$repo/AGENTS.md")" || n=0
	[ "$n" = 0 ] || agents_note="AGENTS.md ($n suite path(s) rewritten, rest kept)"
fi

# the manual of the git commands, as a skill: always the one of this suite version
skill="$repo/.agents/skills/git-commands/SKILL.md"
if [ "$shared" = 0 ] || ! covered "${skill#"$repo"/}"; then
	mkdir -p "$(dirname "$skill")"
	{
		printf -- '---\nname: git-commands\n'
		printf 'description: Manual of every git command of this repository (np, nr, nv, es, subir, integra, arbol, changelog, release, publicar, combinar, encoding, repo-files, iniciar, instalar, ia, ayuda): syntax, when to use each and which role runs it (the Who line of each command). Read it before running any git command here.\n---\n\n'
		sed -e 's/ *<!--[^>]*-->//g' "$SUITE/docs/GIT-COMMANDS.md"
	} >"$skill.tmp"
	mv "$skill.tmp" "$skill"
fi
[ "$update" = 0 ] || qs_retire_renamed_skills "$repo"
bash "$SUITE/scripts/ai-sync.sh" "$repo"

# .gitignore: one managed block (rewritten every time); the older single lines it covers go away
gi="$repo/.gitignore"
touch "$gi"
awk '
  /^# >>> code-quality-suite/ { skip = 1; next }
  /^# <<< code-quality-suite/ { skip = 0; next }
  skip { next }
  $0 == "/.claude/settings.local.json" || $0 == "/.claude/agent-memory-local/" || $0 == "/.claude/worktrees/" \
    || $0 == "/.opencode/node_modules/" || $0 == "/.opencode/package-lock.json" { next }
  { print }' "$gi" >"$gi.tmp"
# why: these files are personal tooling (agents, prompts, local rules), not part of the product
IGNORED=(/AGENTS.md /CLAUDE.md /GEMINI.md /opencode.json /.agents/ /.claude/ /.gemini/ /.opencode/ /knowledge/ /.quality-rules.json
	'/docs/[0-9]*/' /dev_documents/)
{
	cat "$gi.tmp"
	[ -s "$gi.tmp" ] && [ -n "$(tail -c1 "$gi.tmp")" ] && echo
	echo "# >>> code-quality-suite: AI agent files and local rules stay out of the repository (git ia)"
	printf '%s\n' "${IGNORED[@]}"
	echo "# <<< code-quality-suite"
} >"$gi"
rm -f "$gi.tmp"

# files of that list committed before: out of the index, kept on disk
# why: IGNORED holds literal gitignore patterns (the shell never expands them); the loop turns each
# into a git pathspec, and a glob entry needs a trailing "*" there ("*" also crosses "/")
SPECS=()
for e in "${IGNORED[@]}"; do
	case "$e" in *"["*) SPECS+=(":$e*") ;; *) SPECS+=(":$e") ;; esac
done
tracked="$(git -C "$repo" ls-files -- "${SPECS[@]}" | wc -l | tr -d ' ')"
if [ "$tracked" -gt 0 ]; then
	git -C "$repo" rm -r -q --cached --ignore-unmatch -- "${SPECS[@]}"
	git -C "$repo" add .gitignore
	echo "[ia] $tracked AI/local file(s) were committed: taken out of the index (still on disk)."
	echo '     Commit it: git commit -m "chore: keep AI agent files out of the repo"'
fi
if [ "$update" = 1 ]; then
	case "$agents_note" in AGENTS.md) rest="AGENTS.md, " ;; *) rest="$agents_note; " ;; esac
	echo "[ia] $updated file(s) updated, $added added; ${rest}CLAUDE.md, knowledge/ and dev_documents/ untouched; your opencode.json rows kept."
else echo "[ia] $added file(s) added, $kept kept. Next: fill the Project section of AGENTS.md (git ayuda ia)."; fi
