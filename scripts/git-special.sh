#!/usr/bin/env bash
# git-special.sh (git aliases: git docs, git refactor, git tests) - the special branches that need
# nothing but their creation: DOCS, REFACTOR and TESTS.
# qs-alias: docs refactor tests
#   git docs       on '<version>/ORIGINAL', or any branch of the version: creates '<version>/DOCS'
#   git refactor   on '<node>/ORIGINAL': creates '<node>/REFACTOR'
#   git tests      on '<node>/ORIGINAL': creates '<node>/TESTS'
# On '<version>/DOCS', git changelog --escribir writes CHANGELOG.md and the README badge.
# The branch starts at the tip of that ORIGINAL and is checked out. One of each type per node. What
# it accepts (commit types, paths) and when it is integrated come from branches.special.
# The alias name arrives in QS_ALIAS (see configure_repo), so one script serves the three.
# shellcheck disable=SC1091
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/git-flow-lib.sh
. "$DIR/git-flow-lib.sh"
set -euo pipefail

# Print an error and exit.
# Arguments: $@ message. Returns: never (exit 1).
sb_die() {
	echo "[${QS_ALIAS:-special}] $*" >&2
	exit 1
}

# Whether a branch exists locally, on origin, or as a folder of branches.
# Arguments: $1 branch. Returns: 0 when taken; 1 when free.
sb_taken() {
	git show-ref --verify -q "refs/heads/$1" || git show-ref --verify -q "refs/remotes/origin/$1" ||
		[ -n "$(git for-each-ref --count=1 "refs/heads/$1/" "refs/remotes/origin/$1/")" ]
}

# Create the special branch of a type and check it out.
# Arguments: $1 type (DOCS, REFACTOR or TESTS). Returns: 0; exits 1 with the reason when the type is
# disabled, the current branch gives no node, the name is not valid there, the version is locked by
# its MIGRATION, the branch exists, or the work tree cannot switch to it.
sb_create() {
	local type="$1" cur node new base why
	special_enabled "$type" || sb_die "$type is disabled or the flow is not squash (branches.special.$type)"
	cur="$(current_branch)" || sb_die "detached HEAD: check out an ORIGINAL branch first"
	if [ "$(special_prop "$type" AT)" = version ]; then
		node="${cur%%/*}"
	else
		is_parent_branch "$cur" || sb_die "'$cur' is not an ORIGINAL branch: run git $QS_ALIAS on the ORIGINAL of the node"
		node="$(branch_node "$cur")"
	fi
	new="$node/$type"
	why="$(valid_branch_name "$new")" || sb_die "no $type here: $why"
	if git remote get-url origin >/dev/null 2>&1; then git fetch -q --prune origin 2>/dev/null || true; fi
	why="$(special_migration_lock "${new%%/*}" "$new")" && sb_die "$why"
	! sb_taken "$new" || sb_die "'$new' already exists: one $type per $([ "$node" = "${cur%%/*}" ] && echo version || echo node)"
	base="$(best_ref "$node/$QS_BR_LEAF" || true)"
	[ -n "$base" ] || sb_die "'$node/$QS_BR_LEAF' does not exist"
	git branch -q --no-track "$new" "$base"
	git checkout -q "$new" || {
		git branch -q -D "$new"
		sb_die "cannot switch to '$new' (see above): commit or set your changes aside first"
	}
	echo "[$QS_ALIAS] created '$new' from '$base'; $(special_summary "$type")"
	[ "$type" != DOCS ] || echo "[$QS_ALIAS] write the changelog there: git changelog --escribir"
	if command -v qs_publish_new >/dev/null 2>&1; then qs_publish_new "$new" || true; fi
	return 0
}

[ $# -eq 0 ] || {
	sed -n '2,13p' "${BASH_SOURCE[0]}"
	case "$1" in -h | --help) exit 0 ;; *) exit 2 ;; esac
}
qs_policy_load
case "${QS_ALIAS:-}" in
docs) sb_create DOCS ;;
refactor) sb_create REFACTOR ;;
tests) sb_create TESTS ;;
*) sb_die "run it as git docs, git refactor or git tests" ;;
esac
