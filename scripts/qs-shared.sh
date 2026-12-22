#!/usr/bin/env bash
# qs-shared.sh - the shared home: ONE folder per machine (default ~/.code-quality-suite/shared,
# for every suite version; the latest install wins) that holds the AI/agent files the suite
# installs: the skills (.agents/skills, with git-commands), the Claude Code subagents
# (.claude/agents) and the OpenCode agents (.opencode/agents). Never AGENTS.md, CLAUDE.md,
# GEMINI.md, opencode.json, knowledge/, dev_documents/ or .claude/settings.json (the project's).
# Files are read-only for agents. manifest.json lists version, suite path and sha256 per file.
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
# Arguments: $1 suite folder (reads ai-template, docs/GIT-COMMANDS.md, scripts/ai-sync.sh;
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
		sed -e 's/ *<!--[^>]*-->//g' "$suite/docs/GIT-COMMANDS.md"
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
		chmod -R u+w "$home" 2>/dev/null || true
		rm -rf "$home"
		mv "$stage" "$home"
		return 0
	fi
	chmod -R u+w "$stage" 2>/dev/null || true
	rm -rf "$stage"
	return 1
}
