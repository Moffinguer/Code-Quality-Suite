#!/usr/bin/env bash
# Case ci_tags_immutable: scripts/flow-check/tags-immutable.sh, TC4 (tags are never moved or deleted).
# Standalone: bash tests/hooks/cases/ci_tags_immutable.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
CASE_NAME=ci_tags_immutable
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
A=1111111111111111111111111111111111111111
B=2222222222222222222222222222222222222222
Z=0000000000000000000000000000000000000000

# local_entry REF OLD NEW: run the pre-push entry; exit status 0 when it found nothing.
local_entry() {
	bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags-immutable.sh"; fc_tags_immutable_local "$2" "$3" "$4"; fc_status' _ \
		"$SUITE" "$@" >/dev/null 2>&1
}

local_entry refs/tags/1.0.0 "$A" "$B" && fail "tag move accepted" || ok "tag move refused"
local_entry refs/tags/1.0.0 "$A" "$Z" && fail "tag delete accepted" || ok "tag delete refused"
local_entry refs/tags/1.0.1 "$Z" "$B" && ok "new tag ok" || fail "new tag refused"
local_entry refs/tags/1.0.1 "" "$B" && ok "new tag (empty old) ok" || fail "new tag empty old refused"
local_entry refs/tags/1.0.0 "$A" "$A" && ok "same sha ok" || fail "same sha refused"
local_entry refs/heads/x "$A" "$B" && ok "branch moves ignored" || fail "branch judged"

out="$(bash "$CLI" tags --ref refs/tags/1.0.0 --before "$A" --after "$Z" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "deleted" <<<"$out" && ok "CI delete event reported" || fail "CI delete rc=$rc out=$out"
out="$(bash "$CLI" tags --ref refs/tags/1.0.0 --before "$A" --after "$B" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "moved" <<<"$out" && ok "CI update event reported" || fail "CI update rc=$rc out=$out"
