#!/usr/bin/env bash
# Case ci_names: scripts/flow-check/names.sh (names, behind parent, CHECKPOINT on origin).
# Standalone: bash tests/hooks/cases/ci_names.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_names
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
export GIT_CONFIG_GLOBAL="$T/gitconfig" QUALITY_SUITE_DIR="$SUITE"
: >"$GIT_CONFIG_GLOBAL"
CLI="$SUITE/scripts/ci-flow-check.sh"

git init -q --bare -b main "$T/o.git"
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
git remote add origin "$T/o.git"
# why: the allow rule normally comes from .quality-rules.json through the engine; a policy.env stands in
mkdir -p .git/quality-suite
printf "QS_BR_ALLOW=1\nQS_BR_ALLOW_1='^dependabot/'\n" >.git/quality-suite/policy.env
git commit -q --allow-empty -m one
base="$(git rev-parse HEAD)"
# why: 8.0.0/github/Original is never created: it differs from ORIGINAL only in letter case, which
# a case-folding filesystem cannot hold, and the check judges the name it is given
for b in 8.0.0/github/ORIGINAL 8.0.0/github/testing 8.0.0/DOCS/x \
	8.0.0/github/CHECKPOINT-t dependabot/github_actions/x 8.0.0/github/final; do
	git branch "$b"
done
git checkout -q 8.0.0/github/ORIGINAL
git commit -q --allow-empty -m parent-moves
git push -q origin main 8.0.0/github/ORIGINAL 8.0.0/github/final
git fetch -q origin

# run REF [SHA]: run the names check on REF with tip SHA (default: the tip of REF); prints its
# output (stdout and stderr) and returns its exit code.
run() { bash "$CLI" names --ref "$1" --after "${2:-$(git rev-parse "$1")}" 2>&1; }
for b in 8.0.0/github/Original 8.0.0/github/testing 8.0.0/DOCS/x; do
	out="$(run "$b" "$base")" && fail "$b accepted" || ok "refused $b"
	case "$out" in *"names: $b: branch name is not valid"*) ;; *) fail "message of $b: $out" ;; esac
done
for b in main dependabot/github_actions/x; do
	out="$(run "$b")" && ok "accepted $b" || fail "$b refused: $out"
done
out="$(run 8.0.0/github/final)" && fail "behind parent accepted" || ok "behind parent refused"
case "$out" in *"is behind its parent '8.0.0/github/ORIGINAL'; fix: git subir"*) ok "behind message" ;; *) fail "behind message: $out" ;; esac
git rebase -q 8.0.0/github/ORIGINAL 8.0.0/github/final
out="$(run 8.0.0/github/final)" && ok "rebased final accepted" || fail "rebased refused: $out"
out="$(run 8.0.0/github/CHECKPOINT-t)" && fail "CHECKPOINT accepted" || ok "CHECKPOINT on origin refused"
case "$out" in *"CHECKPOINT branch"*) ok "CHECKPOINT message" ;; *) fail "CHECKPOINT message: $out" ;; esac

# local entry point: deletes and non-branch refs are skipped, a bad name is counted
. "$SUITE/scripts/flow-check-lib.sh"
. "$SUITE/scripts/flow-check/names.sh"
z=0000000000000000000000000000000000000000
fc_names_local refs/heads/8.0.0/github/Original "$z" "$z"
fc_names_local refs/tags/x "$z" "$base"
[ "$FC_FINDINGS" = 0 ] && ok "delete and tag skipped" || fail "skips: $FC_FINDINGS findings"
fc_names_local refs/heads/8.0.0/github/Original "$z" "$base" >/dev/null
[ "$FC_FINDINGS" = 1 ] && ok "local refuses a bad name" || fail "local finding count $FC_FINDINGS"

# NC4: the check calls the library functions, it never redefines them
grep -qE '^(valid_branch_name|reserved_segments_ok|parent_branch)\(\)' "$SUITE/scripts/flow-check/names.sh" &&
	fail "names.sh copies a library function" || ok "no copied function"
