#!/usr/bin/env bash
# Cases of git docs, git refactor and git tests (scripts/git-special.sh): the special branches that
# only need to be created. The commands that a refusal of git nr names must exist.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
CASE_NAME=special_create
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash
export QS_PUBLISH=0

git np 6.0.0 >/dev/null
git np ot1 >/dev/null

# --- created at the ORIGINAL of their node and checked out ---------------------------------------
for kind in refactor:REFACTOR tests:TESTS; do
	git checkout -q 6.0.0/ot1/ORIGINAL
	new="6.0.0/ot1/${kind#*:}"
	out="$(git "${kind%:*}" 2>&1)" || fail "git ${kind%:*}: $out"
	[ "$(git branch --show-current)" = "$new" ] && [ "$(git rev-parse "$new")" = "$(git rev-parse 6.0.0/ot1/ORIGINAL)" ] &&
		ok "git ${kind%:*} creates <node>/${kind#*:}" || fail "${kind#*:}: $out"
done
git checkout -q 6.0.0/ot1/ORIGINAL
out="$(git docs 2>&1)" || fail "git docs: $out"
[ "$(git branch --show-current)" = 6.0.0/DOCS ] && [ "$(git rev-parse 6.0.0/DOCS)" = "$(git rev-parse 6.0.0/ORIGINAL)" ] &&
	ok "git docs creates <version>/DOCS from any branch of the version" || fail "DOCS: $out"

# --- refusals change nothing ----------------------------------------------------------------------
before="$(git for-each-ref refs/heads)"
out="$(git docs 2>&1)" && fail "a second DOCS was created"
grep -q "already exists" <<<"$out" && ok "a second DOCS of the version is refused" || fail "second DOCS: $out"
out="$(git tests 2>&1)" && fail "git tests on DOCS"
grep -q "not an ORIGINAL" <<<"$out" && ok "git tests outside an ORIGINAL is refused" || fail "tests on DOCS: $out"
git checkout -q develop
for c in docs refactor tests; do
	out="$(git "$c" 2>&1)" && fail "git $c on develop"
done
[ "$(git for-each-ref refs/heads)" = "$before" ] && ok "on develop the three are refused; no branch is left" || fail "refs moved"
git np 6.1.0 >/dev/null
git migracion >/dev/null 2>&1 || fail "git migracion"
git checkout -q 6.1.0/ORIGINAL
out="$(git docs 2>&1)" && fail "git docs with an open MIGRATION"
grep -q "open MIGRATION" <<<"$out" && ok "an open MIGRATION locks git docs" || fail "lock: $out"

# --- every command that special_command names is an alias ----------------------------------------
missing=""
for kind in MIGRATION DOCS REFACTOR TESTS FORMAT SPIKE ATTEMPT REVIEW QUARANTINE CHECKPOINT; do
	c="$(case_flow_eval "special_command $kind")"
	git config --get "alias.${c#git }" >/dev/null || missing="$missing $c"
done
[ -z "$missing" ] && ok "the creation command of every special type exists" || fail "missing:$missing"
