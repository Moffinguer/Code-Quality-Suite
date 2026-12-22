#!/usr/bin/env bash
# install_mode.sh - bootstrap.sh runs install.sh through bash, so the exec bit does not matter
# (AGENTS section 4.13, the mode 644 bug of the git index on Windows). Standalone: a copy of the
# suite with install.sh and bootstrap.sh at mode 644, its own HOME, global git config and
# temporary folders, and the fake docker of tests/hooks/fake-docker.
# Arguments: none. Output: "ok" on stdout. Exit: 0 when the bootstrap installs the hooks, 1 otherwise.
# why: the index stored these two scripts as 100644 on Windows; a Linux clone then failed with
# "Permission denied" when the callers ran them by path
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# fail MESSAGE...: print "FAIL: <message>" to stderr and end the case with status 1.
# Arguments: the words of the message. Errors: always exits the case with status 1.
fail() {
	echo "FAIL: $*" >&2
	exit 1
}
export FAKE_DOCKER_DIR="$T/docker" QS_NO_PROMPT=1 QS_REPO_FILES=0 QS_SKIP_IMAGE=1
export GIT_CONFIG_GLOBAL="$T/gitconfig" QS_HOME="$T/qs-home"
printf '[init]\n\tdefaultBranch = main\n[user]\n\tname = tester\n\temail = t@example.com\n' >"$GIT_CONFIG_GLOBAL"
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin"
ln -s "$SUITE/tests/hooks/fake-docker" "$T/bin/docker"
export PATH="$T/bin:$PATH"
# why: a copy of the committed tree, so that the test sees the modes of the index and not of the
# checkout; the two scripts are then forced to 644 to reproduce the Windows index
mkdir "$T/suite"
(cd "$SUITE" && git archive HEAD) | tar -x -C "$T/suite" || fail "cannot copy the suite"
chmod 644 "$T/suite/install.sh" "$T/suite/bootstrap.sh"
export QS_SUITE_HOST="$T/suite"
git init -q -b main "$T/repo"
git -C "$T/repo" commit -q --allow-empty -m "chore: initial" || fail "initial commit"
rc=0
bash "$T/suite/bootstrap.sh" "$T/repo" >"$T/bootstrap.out" 2>&1 || rc=$?
[ "$rc" -eq 0 ] || {
	cat "$T/bootstrap.out" >&2
	fail "bootstrap exit $rc with the scripts at 644"
}
grep -q 'Permission denied' "$T/bootstrap.out" && fail "Permission denied in the bootstrap output"
[ -f "$T/repo/.git/hooks/pre-commit" ] || fail "hooks not installed"
echo "ok"
