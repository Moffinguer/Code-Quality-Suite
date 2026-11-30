#!/usr/bin/env bash
# pr.sh - provider-agnostic pull request API for the publish flow. Sourced by the publish
# commands; never run directly. It wraps the provider functions of scripts/forge/forge-lib.sh
# (github.sh, github-pr.sh) and turns "no provider" and "no login" into distinct return codes
# so a caller can print a notice and carry on.
#
# Return codes shared by every qs_pr_* function:
#   0 ok          1 the call failed (API error, nothing found)
#   2 the answer could not be read (qs_pr_commit_merged only)
#   3 no provider (the remote is not a known forge)    4 no CLI or not logged in
#
#   qs_pr_ready [<remote>]                 load the provider; 0 / 3 / 4.
#   qs_pr_open <head> <base> <title> <body-file>   print "<number> <url>".
#   qs_pr_state <n>                        print "<open|merged|closed> <head-sha> <checks>"
#                                          where checks is pending | green | red.
#   qs_pr_commit_pulls <sha>               print "<number> <state> <base> <url>" per PR.
#   qs_pr_commit_merged <sha> <base>       print the PR number; 0 merged into base, 1 not,
#                                          2 unreadable.

_QS_PR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/forge/forge-lib.sh
. "$_QS_PR_DIR/forge-lib.sh"

# Load the provider of a remote and check it can be used.
# Arguments: [remote] (default origin). Returns: 0 ready, 3 no provider, 4 no CLI or no login.
qs_pr_ready() {
	forge_load "${1:-origin}" || return 3
	forge_have_cli && forge_logged_in || return 4
	if [ -f "$QS_FORGE_DIR/$QS_FORGE_PROVIDER-pr.sh" ]; then
		# why: the provider file is chosen at run time
		# shellcheck source=/dev/null
		. "$QS_FORGE_DIR/$QS_FORGE_PROVIDER-pr.sh"
	fi
}

# Open a pull request (or reuse the open one with that head and base).
# Arguments: head base title body-file. Output: "<number> <url>". Returns: 0, 1, 3 or 4.
qs_pr_open() {
	qs_pr_ready || return $?
	forge_pr_open "$@"
}

# Read a pull request: its state, head sha and checks summary.
# Arguments: number. Output: "<open|merged|closed> <head-sha> <pending|green|red>".
# Returns: 0, 1 when it cannot be read, 3 or 4.
qs_pr_state() {
	local st sha rest checks
	qs_pr_ready || return $?
	st="$(forge_pr_state "$1")" || return 1
	read -r st sha rest <<<"$st"
	checks="$(forge_pr_checks "$1")" || return 1
	echo "$st $sha $checks"
}

# List the pull requests of a commit. Arguments: sha.
# Output: "<number> <state> <base> <url>" per PR. Returns: 0, 1, 3 or 4.
qs_pr_commit_pulls() {
	qs_pr_ready || return $?
	forge_commit_pulls "$1"
}

# Tell whether a pull request of a commit is merged into a base branch. Arguments: sha base.
# Output: the PR number when merged. Returns: 0 merged, 1 not merged, 2 unreadable, 3 or 4.
qs_pr_commit_merged() {
	qs_pr_ready || return $?
	forge_commit_merged_into "$1" "$2"
}
