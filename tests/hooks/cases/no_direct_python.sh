#!/usr/bin/env bash
# Case: no direct python3/python call in scripts/ (platform spec task 2); every call must go
# through qs_python from scripts/qs-common.sh, which is the only allowed place.
# Runs under tests/hooks/run.sh, which exports SUITE.
# shellcheck disable=SC2015,SC1091
set -uo pipefail
. "$SUITE/tests/hooks/case-lib.sh"

# why: a call is python/python3/py followed by an option or a heredoc, or $(python...; comments
# and echo/printf messages are not calls
hits="$(grep -rnE '(^|[[:space:];|&(`])(python3?|py)[[:space:]]+(-|<<)|\$\(python3?[[:space:])]' "$SUITE/scripts" |
	grep -v '/qs-common.sh:' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|echo|printf)' || true)"
[ -z "$hits" ] && ok "no direct python call in scripts/" || fail "direct python call(s); use qs_python:
$hits"
