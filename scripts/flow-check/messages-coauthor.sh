#!/usr/bin/env bash
# messages-coauthor.sh - part of the CI flow check "messages": forbidden AI co-author (G4) and
# fixup!/squash!/amend! subjects on shared branches (G5).
# Sourced by ci-flow-check.sh, by the pre-push flow checks stage and by hooks/commit-msg;
# defines functions only.
# why: AGENTS.md rule 10 (no AI co-author, no "Generated with" line) and the squash flow (an
# ORIGINAL, develop or main never holds a fixup commit) are checked in one place.

# FC_COAUTHOR_DEFAULT: fallback list, the same one as commit.forbidden_coauthors in
# engine/policy.py. QS_COMMIT_FORBIDDEN_COAUTHORS (globs joined by '|', exported from the policy)
# replaces it when set.
FC_COAUTHOR_DEFAULT='Claude|Anthropic|GPT|OpenAI|Copilot|Gemini|Aider|Codex|*@anthropic.com|*@openai.com'

# fc_coauthor_forbidden_line LINE: tell whether one message line credits an AI model.
# Reusable predicate (also called by messages-fork.sh).
# Arguments: $1 one line of a commit message. A line is forbidden when it is a "Generated with/by"
# line, or a Co-Authored-By trailer whose name or e-mail matches an entry of the list
# QS_COMMIT_FORBIDDEN_COAUTHORS ('|'-separated, FC_COAUTHOR_DEFAULT when unset). An entry with
# '*' or '?' is a glob matched against the whole name and the whole e-mail; a bare word matches
# anywhere in either. All comparisons are case-insensitive.
# Return value: 0 when the line is forbidden, 1 when it is fine (human co-authors are fine).
fc_coauthor_forbidden_line() {
	local line="${1,,}" val name email g globs
	if [[ $line =~ ^[^[:alnum:]]*generated\ (with|by)\  ]]; then return 0; fi
	[[ $line =~ ^[[:space:]]*co-authored-by:[[:space:]]*(.*)$ ]] || return 1
	val="${BASH_REMATCH[1]}"
	name="${val%%<*}"
	email=""
	if [[ $val == *"<"*">"* ]]; then
		email="${val#*<}"
		email="${email%%>*}"
	fi
	name="${name%"${name##*[![:space:]]}"}"
	globs="${QS_COMMIT_FORBIDDEN_COAUTHORS-$FC_COAUTHOR_DEFAULT}"
	local IFS='|'
	for g in $globs; do
		[ -n "$g" ] || continue
		g="${g,,}"
		case "$g" in
		*'*'* | *'?'*)
			# shellcheck disable=SC2254 # why: the entry is a glob by design
			case "$name" in $g) return 0 ;; esac
			# shellcheck disable=SC2254
			case "$email" in $g) return 0 ;; esac
			;;
		*)
			case "$name" in *"$g"*) return 0 ;; esac
			case "$email" in *"$g"*) return 0 ;; esac
			;;
		esac
	done
	return 1
}

# fc_coauthor_bad_lines MESSAGE: print the lines of a commit message that credit an AI model.
# Arguments: $1 the whole message (each line goes through fc_coauthor_forbidden_line).
# Output: the bad lines, one per line. Return value: 0.
fc_coauthor_bad_lines() {
	local line
	while IFS= read -r line; do
		if fc_coauthor_forbidden_line "$line"; then printf '%s\n' "$line"; fi
	done <<<"$1"
	return 0
}

# fc_coauthor_check MESSAGE: tell whether a commit message credits an AI model (G4).
# Arguments: $1 the whole message. Output: an explanation on stderr when it does.
# Return value: 0 when the message is clean, 1 when it has a forbidden line.
fc_coauthor_check() {
	local bad
	bad="$(fc_coauthor_bad_lines "$1")"
	[ -n "$bad" ] || return 0
	{
		echo "commit-msg: the message credits an AI model (AGENTS.md rule 10):"
		printf '%s\n' "$bad" | sed 's/^/    /'
		echo "  Remove the Co-Authored-By / Generated with line; human co-authors stay allowed."
	} >&2
	return 1
}

# fc_coauthor_shared REF: tell whether a ref is a shared branch (ORIGINAL, develop or main).
# Arguments: $1 a branch name or refs/heads/<name>. Return value: 0 when shared, 1 otherwise.
fc_coauthor_shared() {
	local b="${1#refs/heads/}"
	case "$b" in develop | main | ORIGINAL | */ORIGINAL) return 0 ;; esac
	return 1
}

# fc_coauthor_fixups REF SHA...: report fixup!/squash!/amend! subjects among commits (G5).
# Arguments: $1 the ref, then the commits to inspect. Output: one finding per commit through
# fc_finding. Return value: 0.
fc_coauthor_fixups() {
	local ref="$1" sha subj
	shift
	for sha in "$@"; do
		subj="$(git log -1 --format=%s "$sha")"
		case "$subj" in
		"fixup! "* | "squash! "* | "amend! "*)
			fc_finding messages "${sha:0:10}" "'${subj}' on shared branch ${ref#refs/heads/}" "autosquash it into its target before it reaches an ORIGINAL, develop or main"
			;;
		esac
	done
	return 0
}

# fc_messages_coauthor REF BEFORE AFTER REMOTE: CI entry of the part (G5; G4 runs in the hook).
# Arguments: as the dispatcher. Return value: 0; findings through fc_finding.
fc_messages_coauthor() {
	local ref="$1" before="${2:-}" after="${3:-}" remote="${4:-origin}" commits
	fc_coauthor_shared "$ref" || return 0
	commits="$(fc_commits "$before" "$after" "$remote")" || return 0
	# shellcheck disable=SC2086 # why: one sha per word
	fc_coauthor_fixups "$ref" $commits
	return 0
}

# fc_messages_coauthor_local REF OLD NEW: pre-push entry of the part (G5).
# Arguments: $1 full ref, $2 old remote sha, $3 new sha. Deleted refs and tags are skipped.
# Return value: 0; findings through fc_finding.
fc_messages_coauthor_local() {
	[ -n "${3//0/}" ] || return 0
	case "$1" in refs/heads/*) ;; *) return 0 ;; esac
	[ "${QS_BR_ENFORCE:-block}" != off ] || return 0
	fc_messages_coauthor "$1" "$2" "$3" origin
}
