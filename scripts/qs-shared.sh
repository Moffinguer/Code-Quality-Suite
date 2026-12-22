#!/usr/bin/env bash
# qs-shared.sh - the shared home: ONE folder per machine (default ~/.code-quality-suite/shared,
# for every suite version; the latest install wins) that holds the AI/agent files the suite
# installs: the skills (.agents/skills, with git-commands), the Claude Code subagents
# (.claude/agents) and the OpenCode agents (.opencode/agents). Never AGENTS.md, CLAUDE.md,
# GEMINI.md, opencode.json, knowledge/, dev_documents/ or .claude/settings.json (the project's).
# Files are read-only for agents. manifest.json lists version, suite path and sha256 per file;
# the sibling file <home>.history keeps every "path sha256" ever shipped, so an old copy that the
# user never edited can be told from a real override (qs_shared_item_stale).
# Sourced by install.sh; defines functions only and changes no shell option.
#   QS_SHARED_HOME  overrides the folder (tests); QS_SHARED=0 disables it (callers check).

# qs_shared_home: print the shared home folder.
# Arguments: none. Return value: 0. Environment: QS_SHARED_HOME overrides the default.
qs_shared_home() {
	printf '%s' "${QS_SHARED_HOME:-${HOME:-/tmp}/.code-quality-suite/shared}"
}

# _qs_sha256 FILE: print the SHA-256 of FILE (sha256sum, or shasum on macOS).
# Arguments: $1 a file. Return value: 0; 1 when neither tool exists.
_qs_sha256() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{print $1}'
	else return 1; fi
}

# _qs_shared_stage SUITE STAGE: write the files of the manifest into the empty folder STAGE.
# Arguments: $1 suite folder (reads ai-template, docs/en/GIT-COMMANDS.md, scripts/ai-sync.sh;
# <SUITE> becomes this path); $2 an existing empty folder. Return value: 0; non-zero when a step
# fails.
_qs_shared_stage() {
	local suite="$1" stage="$2" tpl="$1/ai-template" f rel
	mkdir -p "$stage/.agents/skills" "$stage/.claude/agents"
	(cd "$tpl" && find .agents/skills .claude/agents -type f -print0) |
		while IFS= read -r -d '' rel; do
			f="$tpl/$rel"
			mkdir -p "$stage/$(dirname "$rel")"
			sed "s|<SUITE>|${suite//|/\\|}|g" "$f" >"$stage/$rel"
		done
	# the manual of the git commands, as a skill (same text as ai-init.sh writes)
	mkdir -p "$stage/.agents/skills/git-commands"
	{
		printf -- '---\nname: git-commands\n'
		printf 'description: Manual of every git command of this repository (np, nr, nv, es, subir, integra, arbol, changelog, release, publicar, combinar, encoding, repo-files, iniciar, instalar, ia, ayuda): syntax, when to use each and which role runs it (the Who line of each command). Read it before running any git command here.\n---\n\n'
		sed -e 's/ *<!--[^>]*-->//g' "$suite/docs/en/GIT-COMMANDS.md"
	} >"$stage/.agents/skills/git-commands/SKILL.md"
	# OpenCode agents: ai-sync derives them from .claude/agents; its skills copy is not kept
	# why: ai-sync writes the OpenCode agents only where opencode.json exists; it is removed after
	cp "$tpl/opencode.json" "$stage/opencode.json"
	bash "$suite/scripts/ai-sync.sh" "$stage" >/dev/null || return 1
	rm -f "$stage/opencode.json"
	rm -rf "${stage:?}/.claude/skills"
}

# _qs_shared_manifest STAGE VERSION SUITE: write STAGE/manifest.json (version, suite path, one
# entry per file with its sha256). Arguments: $1 stage folder; $2 suite version; $3 suite folder.
# Return value: 0; 1 when no SHA-256 tool exists.
_qs_shared_manifest() {
	local stage="$1" v="$2" suite="$3" rel sum first=1
	{
		printf '{\n  "version": "%s",\n  "suite": "%s",\n  "files": [' "$v" "$suite"
		while IFS= read -r rel; do
			sum="$(_qs_sha256 "$stage/$rel")" || return 1
			[ "$first" = 1 ] || printf ','
			first=0
			printf '\n    {"path": "%s", "sha256": "%s"}' "$rel" "$sum"
		done < <(cd "$stage" && find . -type f ! -name manifest.json | sed 's|^\./||' | LC_ALL=C sort)
		printf '\n  ]\n}\n'
	} >"$stage/manifest.json"
}

# _qs_shared_history STAGE FILE: add the "path sha256" pairs of STAGE/manifest.json to FILE
# (created when missing, sorted, no duplicates). Arguments: $1 stage folder; $2 history file.
# Return value: 0.
_qs_shared_history() {
	local stage="$1" hist="$2" tmp
	tmp="$hist.tmp.$$"
	{
		if [ -f "$hist" ]; then cat "$hist"; fi
		sed -n 's/.*"path": "\([^"]*\)", "sha256": "\([0-9a-f]*\)".*/\1 \2/p' "$stage/manifest.json"
	} | LC_ALL=C sort -u >"$tmp"
	mv "$tmp" "$hist"
}

# qs_shared_build SUITE VERSION: create or refresh the shared home from SUITE (read-only files
# plus manifest.json). It is built in a sibling folder and swapped in, so a reader never sees a
# half-written home. Arguments: $1 suite folder (the pinned copy); $2 its version. Return value:
# 0 on success (prints nothing); 1 when the build fails (the old home is left as it was).
qs_shared_build() {
	local suite="$1" v="$2" home stage
	home="$(qs_shared_home)"
	[ -d "$suite/ai-template" ] || return 1
	mkdir -p "$(dirname "$home")"
	stage="$home.tmp.$$"
	chmod -R u+w "$stage" 2>/dev/null || true
	rm -rf "$stage"
	mkdir -p "$stage"
	if _qs_shared_stage "$suite" "$stage" && _qs_shared_manifest "$stage" "$v" "$suite"; then
		find "$stage" -type f -exec chmod a-w {} +
		_qs_shared_history "$stage" "$home.history"
		chmod -R u+w "$home" 2>/dev/null || true
		rm -rf "$home"
		mv "$stage" "$home"
		return 0
	fi
	chmod -R u+w "$stage" 2>/dev/null || true
	rm -rf "$stage"
	return 1
}

# qs_shared_ready: tell whether projects should link to the shared home.
# Arguments: none. Return value: 0 when QS_SHARED is not 0 and the home has a manifest; 1 otherwise.
qs_shared_ready() {
	[ "${QS_SHARED:-1}" != 0 ] && [ -f "$(qs_shared_home)/manifest.json" ]
}

# qs_shared_items: list the linkable items of the shared home, one project-relative path per line:
# one folder per skill (.agents/skills/<skill>) and one file per agent (.claude/agents/<f>.md,
# .opencode/agents/<f>.md). Never a whole folder, so a project's own skills and agents coexist.
# Arguments: none. Return value: 0 (prints nothing when the home is empty).
qs_shared_items() {
	local h d f
	h="$(qs_shared_home)"
	for d in "$h"/.agents/skills/*/; do
		[ -d "$d" ] && echo ".agents/skills/$(basename "$d")"
	done
	for f in "$h"/.claude/agents/*.md "$h"/.opencode/agents/*.md; do
		[ -f "$f" ] && echo "${f#"$h"/}"
	done
	return 0
}

# qs_shared_item_state REPO REL: print how one shared item is present in a project.
# Arguments: $1 repository root; $2 an item of qs_shared_items. Return value: 0; stdout is one of
# link (symlink or junction) | copy (identical to the shared item) | override (a real file or
# folder that differs: the project's own, never overwritten) | broken | missing.
qs_shared_item_state() {
	local repo="$1" rel="$2" st
	st="$(qs_link_state "$repo/$rel")"
	case "$st" in
	symlink | junction) echo link ;;
	copy)
		if diff -r -q "$(qs_shared_home)/$rel" "$repo/$rel" >/dev/null 2>&1; then echo copy; else echo override; fi
		;;
	*) echo "$st" ;;
	esac
}

# qs_shared_link REPO REL: link one shared item into a project (copy when links are not possible;
# the copy is made writable). Arguments: $1 repository root; $2 an item of qs_shared_items.
# Return value: 0 on success; 1 when qs_link fails.
qs_shared_link() {
	local repo="$1" rel="$2"
	qs_link "$(qs_shared_home)/$rel" "$repo/$rel" || return 1
	if [ "$(qs_link_state "$repo/$rel")" = copy ]; then chmod -R u+w "$repo/$rel"; fi
	return 0
}

# qs_shared_item_stale REPO REL: tell whether the copy of an item in a project is an OLD shared
# version the user never edited: it differs from the shared item, yet every file of it matches a
# "path sha256" of the history. Arguments: $1 repository root; $2 an item of qs_shared_items.
# Return value: 0 when it is such an unchanged old copy; 1 otherwise (links, missing, real overrides).
qs_shared_item_stale() {
	local repo="$1" rel="$2" hist f sub sum n=0
	hist="$(qs_shared_home).history"
	[ -f "$hist" ] || return 1
	[ "$(qs_shared_item_state "$repo" "$rel")" = override ] || return 1
	while IFS= read -r -d '' f; do
		sub="${f#"$repo"/}"
		sum="$(_qs_sha256 "$f")" || return 1
		grep -qxF "$sub $sum" "$hist" || return 1
		n=$((n + 1))
	done < <(find "$repo/$rel" -type f -print0)
	[ "$n" -gt 0 ]
}

# _qs_renamed_skills: print "old new sha256" per renamed shipped skill, the hash being that of the
# SKILL.md shipped under the old name.
# why: the history of a machine only knows the versions installed on it
# Arguments: none. Return value: 0.
_qs_renamed_skills() {
	sed 's/^\t//' <<'ROWS'
	base-compartida shared-base 089c23ae565f468023916c613c60b2513160fb300e21b500285e3b07e16c0fd9
	cambio-minimo minimal-change b0c05a6b50c040ba1c6ec25dd1a6821b332e3d1840a22e21594a3ddab5689912
	informe-visual visual-report 6da9fbcfc62dbbdf7053e8df1d627220754b85b94383beab70aafd8fb6de4be8
	nunca-parado never-idle 6e9a361302eb45ded111d79d29473e1a9d9d39276cab19de16f57f94bec15a99
	recursos-minimos lean-resources d539aaf11633a1ee4976c76e2f0ab9be087a47a0e445bd2b9db812417c4d3cde
	salida-concisa concise-output 8bb62ee716ae9d27f682f89c8b240246961c22c945e6106b241a2382a22c88eb
	salida-en-vivo live-output eb207d493639df7af382454f0ace84dfd98c41299153f76b851784a5f0120e42
ROWS
}

# _qs_shipped_folder REPO REL SUM: tell whether every file of the folder is an unedited shipped one:
# its hash is SUM (its SKILL.md) or a "path sha256" of the history; line ends do not count.
# Arguments: $1 repository root; $2 the folder, relative to it; $3 the hash. Return value: 0 when
# it is; 1 otherwise (also when empty).
_qs_shipped_folder() {
	local repo="$1" rel="$2" known="$3" hist f sub sum n=0
	hist="$(qs_shared_home).history"
	while IFS= read -r -d '' f; do
		sub="${f#"$repo"/}"
		sum="$(tr -d '\r' <"$f" | _qs_sha256 /dev/stdin)" || return 1
		if [ "$sub" != "$rel/SKILL.md" ] || [ "$sum" != "$known" ]; then
			grep -qxF "$sub $sum" "$hist" 2>/dev/null || return 1
		fi
		n=$((n + 1))
	done < <(find "$repo/$rel" -mindepth 1 ! -type d -print0)
	[ "$n" -gt 0 ]
}

# qs_retire_renamed_skills REPO: remove the folders that renamed skills left behind, only next to
# the new one: a dangling link or an unedited shipped copy goes; anything else is kept with a note.
# Arguments: $1 repository root. Return value: 0; prints one line per folder found.
qs_retire_renamed_skills() {
	local repo="$1" old new sum rel
	while read -r old new sum; do
		rel=".agents/skills/$old"
		[ -e "$repo/.agents/skills/$new" ] || continue
		case "$(qs_link_state "$repo/$rel")" in
		missing) continue ;;
		broken) qs_unlink "$repo/$rel" ;;
		copy)
			if _qs_shipped_folder "$repo" "$rel" "$sum"; then
				qs_unlink "$repo/$rel"
			else
				echo "[ia] kept $rel: edited, though the skill is now $new (move your changes, then delete it)"
				continue
			fi
			;;
		*)
			echo "[ia] kept $rel: your link, though the skill is now $new"
			continue
			;;
		esac
		echo "[ia] removed $rel (renamed to $new)"
	done < <(_qs_renamed_skills)
	return 0
}

# qs_shared_refresh_repo REPO: turn every unchanged old copy of a shared item back into a link
# (a fresh copy where links are not possible). Real overrides are never touched.
# Arguments: $1 repository root. Return value: 0; prints the number of items refreshed.
qs_shared_refresh_repo() {
	local repo="$1" rel n=0
	while IFS= read -r rel; do
		if qs_shared_item_stale "$repo" "$rel" && qs_shared_link "$repo" "$rel"; then n=$((n + 1)); fi
	done < <(qs_shared_items)
	echo "$n"
}

# qs_shared_refresh_all: refresh every installed repository of this machine (QS_HOME/repos.list)
# after a reinstall. Arguments: none. Return value: 0; prints "N repos refrescados" when N > 0.
qs_shared_refresh_all() {
	local list="${QS_HOME:-${HOME:-/tmp}/.config/code-quality-suite}/repos.list" r c repos=0
	[ -f "$list" ] || return 0
	while IFS= read -r r; do
		{ [ -d "$r/.git" ] || [ -f "$r/.git" ]; } || continue
		c="$(qs_shared_refresh_repo "$r")"
		if [ "$c" -gt 0 ]; then repos=$((repos + 1)); fi
	done <"$list"
	if [ "$repos" -gt 0 ]; then echo "[install] $repos repos refrescados"; fi
	return 0
}
