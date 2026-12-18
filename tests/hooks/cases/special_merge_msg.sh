#!/usr/bin/env bash
# Cases of the pre-merge-commit refusal text for special branches (si_merge_refusal, 7.2.1 bug):
# the refusal names the branch once, and the line says the branch is never merged into the target.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

V=6.0.0 N="6.0.0/ot1"
git np "$V" >/dev/null && git np ot1 >/dev/null || fail "tree $N"
git checkout -q "$N/ORIGINAL"

# merge_line BRANCH: merge BRANCH into the checked-out ORIGINAL with --no-ff (the hook runs) and
# print the pre-merge-commit line of its output. Returns: 0; fails the case when it is accepted.
merge_line() {
	local out
	out="$(git merge --no-ff -m "chore: merge" "$1" 2>&1)" && fail "merge of $1 was accepted"
	git merge --abort 2>/dev/null || git reset -q --hard HEAD
	grep "pre-merge-commit" <<<"$out" || fail "merge of $1: no pre-merge-commit line: $out"
}

# one_name LINE BRANCH: the BRANCH text appears exactly once in LINE. Returns: 0 or 1.
one_name() {
	[ "$(grep -o -- "$2" <<<"$1" | wc -l)" = 1 ]
}

for b in "$N/SPIKE" "$N/t/ATTEMPT-1"; do
	git checkout -q -b "$b" "$N/ORIGINAL" || fail "create $b"
	printf '%s\n' "$b" >"s-$(basename "$b").txt"
	git add -A && git commit -q -m "chore: add $(basename "$b")" || fail "commit on $b"
	git checkout -q "$N/ORIGINAL" || fail "back to ORIGINAL"
	line="$(merge_line "$b")"
	grep -q "never merged into '$N/ORIGINAL'" <<<"$line" && one_name "$line" "$b" &&
		ok "refusal names $b once: $line" || fail "refusal of $b: $line"
done
