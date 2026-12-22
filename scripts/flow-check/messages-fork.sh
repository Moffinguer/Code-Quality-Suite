#!/usr/bin/env bash
# messages-fork.sh - part of the CI flow check "messages": fork and bot PR commits (MC5) and the
# G6 web-commit notice. Sourced by ci-flow-check.sh after messages.sh; defines functions only.
# Fork or bot detection (any one): QS_PR_FORK=true (the workflow sets it when the PR head repo
# is not the base repo), GITHUB_HEAD_REF=dependabot/*, GITHUB_ACTOR=*[bot], or a commit whose
# author e-mail is a bot account (*[bot]@...).
# On such commits the message and Files: problems of fc_messages are notices (through the
# fc_messages_external hook); a forbidden AI co-author (G4) stays an error, judged here with
# fc_coauthor_forbidden_line of messages-coauthor.sh when that function is defined.

# fc_fork_context: tell whether the whole run is a fork or bot PR (environment only).
# Return value: 0 when it is, 1 otherwise.
fc_fork_context() {
	[ "${QS_PR_FORK:-}" = true ] && return 0
	case "${GITHUB_HEAD_REF:-}" in dependabot/*) return 0 ;; esac
	case "${GITHUB_ACTOR:-}" in *"[bot]") return 0 ;; esac
	return 1
}

# fc_messages_external SHA: severity hook of fc_messages_one; tell whether a commit is judged
# as coming from a fork or a bot (environment, or a bot author e-mail).
# Arguments: $1 the commit. Return value: 0 when it is, 1 otherwise.
fc_messages_external() {
	local email
	fc_fork_context && return 0
	email="$(git log -1 --format=%ae "$1")"
	case "${email,,}" in *"[bot]@"*) return 0 ;; esac
	return 1
}

# fc_fork_g4 SHA: error for every forbidden AI co-author or "Generated with" line of a commit.
# Arguments: $1 the commit. Needs fc_coauthor_forbidden_line (messages-coauthor.sh); without it
# nothing is judged here (the dependency is reported by the owner of that file).
# Output: one fc_finding per line. Return value: 0.
fc_fork_g4() {
	local sha="$1" line
	declare -F fc_coauthor_forbidden_line >/dev/null || return 0
	while IFS= read -r line; do
		if fc_coauthor_forbidden_line "$line"; then
			fc_finding messages "${sha:0:10}" "forbidden AI co-author or Generated with line: $line (rule 10)" "git commit --amend and remove it"
		fi
	done < <(git log -1 --format=%B "$sha")
	return 0
}

# fc_messages_fork REF BEFORE AFTER [REMOTE]: G4 on fork/bot commits and the G6 web-commit notice.
# Arguments: REF the pushed ref (full or short); BEFORE, AFTER, REMOTE as fc_commits.
# Return value: 0 (reports through fc_finding and fc_notice).
fc_messages_fork() {
	local ref="${1:-}" before="${2:-}" after="${3:-}" remote="${4:-origin}" sha commits short model=0 subj
	commits="$(fc_commits "$before" "$after" "$remote")" || return 0
	short="${ref#refs/heads/}"
	case "$short" in [0-9]*.[0-9]*.[0-9]*/*) model=1 ;; esac
	while IFS= read -r sha; do
		[ -n "$sha" ] || continue
		if fc_messages_external "$sha"; then fc_fork_g4 "$sha"; fi
		[ "$model" = 1 ] || continue
		[ "$(git log -1 --format='%cn <%ce>' "$sha")" = "GitHub <noreply@github.com>" ] || continue
		subj="$(git log -1 --format=%s "$sha")"
		case "$subj" in "chore(release):"*) continue ;; esac
		fc_notice messages "${sha:0:10}" "committed through the GitHub web interface on a model branch (G6)"
	done <<<"$commits"
	return 0
}
