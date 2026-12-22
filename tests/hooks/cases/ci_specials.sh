#!/usr/bin/env bash
# Case ci_specials: scripts/flow-check/specials.sh (paths, CHANGELOG/badge only on DOCS, FORMAT
# check with a notice when the suite image is missing).
# Standalone: bash tests/hooks/cases/ci_specials.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_specials
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
export GIT_CONFIG_GLOBAL="$T/gitconfig" QUALITY_SUITE_DIR="$SUITE"
: >"$GIT_CONFIG_GLOBAL"
CLI="$SUITE/scripts/ci-flow-check.sh"

git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
mkdir -p .git/quality-suite
printf '# T\n<!-- qs:version -->v1<!-- /qs:version -->\n' >README.md
printf '# Changes\n' >CHANGELOG.md
git add -A
git commit -q -m "chore: base" --no-verify
base="$(git rev-parse HEAD)"

# mk BRANCH FILE TEXT: a branch off base with one commit that writes FILE (git commit-tree, no hook).
# Arguments: $1 branch, $2 path, $3 content. Output: nothing; the branch points at the commit.
mk() {
	local tree c
	tree="$(
		export GIT_INDEX_FILE="$T/idx"
		git read-tree "$base"
		blob="$(printf '%s\n' "$3" | git hash-object -w --stdin)"
		git update-index --add --cacheinfo "100644,$blob,$2"
		git write-tree
	)"
	c="$(git commit-tree "$tree" -p "$base" -m "chore: change $2")"
	git branch -f "$1" "$c"
}
# run REF: run the specials check on base..tip of REF; prints its output (stdout and stderr) and
# returns its exit code.
run() { bash "$CLI" specials --ref "$1" --before "$base" --after "$(git rev-parse "$1")" 2>&1; }

mk 8.0.0/github/TESTS src/main.c "int x;"
out="$(run 8.0.0/github/TESTS)" && fail "path outside TESTS accepted" || ok "path violation refused"
case "$out" in *"src/main.c: not allowed on a TESTS branch"*) ok "path message" ;; *) fail "path message: $out" ;; esac

mk 8.0.0/github/TESTS tests/a.sh "echo a"
out="$(run 8.0.0/github/TESTS)" && ok "path inside TESTS accepted" || fail "inside refused: $out"

mk 8.0.0/github/TESTS CHANGELOG.md "# changed"
out="$(run 8.0.0/github/TESTS)" && fail "CHANGELOG on TESTS accepted" || ok "CHANGELOG on a non-DOCS special refused"
case "$out" in *"only the DOCS branch writes the changelog"*) ok "changelog message" ;; *) fail "changelog message: $out" ;; esac

mk 8.0.0/github/TESTS README.md "<!-- qs:version -->v2<!-- /qs:version -->"
out="$(run 8.0.0/github/TESTS)" && fail "badge on TESTS accepted" || ok "badge on a non-DOCS special refused"

mk 8.0.0/DOCS CHANGELOG.md "# changed"
out="$(run 8.0.0/DOCS)" && ok "CHANGELOG on DOCS accepted" || fail "DOCS refused: $out"

mk 8.0.0/github/ot1 src/main.c "int x;"
out="$(run 8.0.0/github/ot1)" && ok "ordinary branch ignored" || fail "ordinary refused: $out"

# FORMAT: no docker/image -> a notice and no finding, never a silent pass
mk 8.0.0/github/FORMAT src/main.c "int x;"
mkdir -p "$T/nodocker"
printf '#!/bin/sh\nexit 1\n' >"$T/nodocker/docker"
chmod +x "$T/nodocker/docker"
out="$(PATH="$T/nodocker:$PATH" run 8.0.0/github/FORMAT)" && ok "FORMAT without docker passes" || fail "FORMAT refused: $out"
case "$out" in *"notice: specials: 8.0.0/github/FORMAT: format check skipped"*) ok "no-image notice" ;; *) fail "notice missing: $out" ;; esac

# local entry point: deletes and tags skipped; a violation counts
. "$SUITE/scripts/flow-check-lib.sh"
. "$SUITE/scripts/flow-check/specials.sh"
z=0000000000000000000000000000000000000000
fc_specials_local refs/heads/8.0.0/github/TESTS "$z" "$z"
fc_specials_local refs/tags/x "$z" "$base"
[ "$FC_FINDINGS" = 0 ] && ok "delete and tag skipped" || fail "skips: $FC_FINDINGS findings"
mk 8.0.0/github/TESTS src/main.c "int x;"
fc_specials_local refs/heads/8.0.0/github/TESTS "$base" "$(git rev-parse 8.0.0/github/TESTS)" >/dev/null
[ "$FC_FINDINGS" = 1 ] && ok "local counts a violation" || fail "local finding count $FC_FINDINGS"

# the check calls the library functions, it never redefines them
grep -qE '^(special_check_staged|special_kind|special_compile_globs)\(\)' "$SUITE/scripts/flow-check/specials.sh" &&
	fail "specials.sh copies a library function" || ok "no copied function"
