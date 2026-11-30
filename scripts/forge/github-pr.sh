#!/usr/bin/env bash
# github-pr.sh - GitHub pull request lookups by commit (extends the provider contract of
# scripts/forge/forge-lib.sh; sourced by scripts/forge/pr.sh after github.sh). Needs
# QS_FORGE_REPO and forge_gh from github.sh.

# List the pull requests that contain a commit (GET commits/<sha>/pulls).
# Arguments: sha. Output: one line per PR, "<number> <open|merged|closed> <base-ref> <url>".
# Returns: 0, 1 when the answer cannot be read.
forge_commit_pulls() {
	local out
	out="$(forge_gh api "repos/$QS_FORGE_REPO/commits/$1/pulls" 2>/dev/null)" || return 1
	printf '%s' "$out" | python3 -I -c '
import json, sys
try:
    prs = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
for p in prs:
    state = "merged" if p.get("merged_at") else p.get("state", "closed")
    print(p["number"], state, p["base"]["ref"], p.get("html_url", "-"))' 2>/dev/null
}

# Tell whether a pull request that contains a commit was merged into a base branch.
# Arguments: sha base. Output: the number of the first such PR, when there is one.
# Returns: 0 merged into base, 1 not merged there, 2 the answer could not be read.
forge_commit_merged_into() {
	local lines n state base
	lines="$(forge_commit_pulls "$1")" || return 2
	while read -r n state base _; do
		if [ "$state" = merged ] && [ "$base" = "$2" ]; then
			echo "$n"
			return 0
		fi
	done <<<"$lines"
	return 1
}
