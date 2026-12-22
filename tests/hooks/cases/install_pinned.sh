#!/usr/bin/env bash
# Case: install.sh pins the suite (7.2.0 bugs/suite_copy). A repository installed from a suite
# git checkout runs a per-version copy under $QS_HOME/suite/<version>, so switching branches in the
# checkout never changes its hooks; --dev (or QS_DEV_SUITE=1) points to the working checkout.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

unset QS_DEV_SUITE
export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1

# dir_of REPO: print QUALITY_SUITE_DIR of a repository. Arguments: REPO. Returns: 0.
dir_of() { sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$1/.git/hooks/quality-suite.env"; }

# a throwaway suite checkout (a clone of this suite), tagged with its VERSION
CK="$T/suite-checkout"
git clone -q "$SUITE" "$CK" 2>/dev/null || fail "cannot clone the suite"
git -C "$CK" config user.email t@example.com
git -C "$CK" config user.name tester
V="$(tr -d '[:space:]' <"$CK/VERSION")"
git -C "$CK" tag "$V"

mkrepo() { # $1 = folder; prints nothing
	git init -q -b main "$1"
	git -C "$1" config user.email t@example.com
	git -C "$1" config user.name tester
}

# ---- pinned: the repo points to a copy under QS_HOME, not to the checkout
mkrepo "$T/pin-a"
"$CK/install.sh" "$T/pin-a" >/dev/null 2>&1 || fail "install from the checkout failed"
D="$(dir_of "$T/pin-a")"
[ "$D" = "$QS_HOME/suite/$V" ] && [ -f "$D/VERSION" ] && ok "pinned: points to $QS_HOME/suite/$V" ||
	fail "pinned: QUALITY_SUITE_DIR is '$D'"
[ "$D" != "$CK" ] && [ ! -d "$D/.git" ] && ok "pinned: a plain copy, not the checkout" || fail "pinned: not a copy"

# ---- switching the checkout does not change the project
git -C "$CK" switch -q -c other
printf '9.9.9\n' >"$CK/VERSION"
git -C "$CK" commit -qam "chore: bump" --no-verify
[ "$(dir_of "$T/pin-a")" = "$D" ] && [ "$(tr -d '[:space:]' <"$D/VERSION")" = "$V" ] &&
	ok "switch: the repo keeps the pinned copy of $V" || fail "switch: the pinned copy changed"

# ---- a second repo of the same version reuses the copy (once per version)
mkrepo "$T/pin-b"
git -C "$CK" switch -q --detach "$V"
"$CK/install.sh" "$T/pin-b" >/dev/null 2>&1 || fail "second install failed"
[ "$(dir_of "$T/pin-b")" = "$D" ] && ok "reuse: same folder for the same version" || fail "reuse: different folder"

# ---- --dev and QS_DEV_SUITE=1 keep the old behaviour
mkrepo "$T/dev-a"
"$CK/install.sh" --dev "$T/dev-a" >/dev/null 2>&1 || fail "--dev install failed"
[ "$(dir_of "$T/dev-a")" = "$CK" ] && ok "--dev: points to the working checkout" || fail "--dev: '$(dir_of "$T/dev-a")'"
mkrepo "$T/dev-b"
QS_DEV_SUITE=1 "$CK/install.sh" "$T/dev-b" >/dev/null 2>&1 || fail "QS_DEV_SUITE install failed"
[ "$(dir_of "$T/dev-b")" = "$CK" ] && ok "QS_DEV_SUITE=1: points to the working checkout" || fail "QS_DEV_SUITE=1 differs"

# ---- the pinned copy installs itself in place (git actualizar-suite from it)
mkrepo "$T/pin-c"
"$D/install.sh" "$T/pin-c" >/dev/null 2>&1 || fail "install from the pinned copy failed"
[ "$(dir_of "$T/pin-c")" = "$D" ] && ok "pinned copy: installs pointing to itself" || fail "pinned copy: differs"
