#!/usr/bin/env bash
# Case: the list of installed repositories (QS_HOME/repos.list) is read on every system, Git Bash
# included, where the paths have the /c/... form native git only reads through path conversion:
# qs_repos, --status (live and missing repositories), changed files and the re-pointing update.
# Loading the docker library turns that conversion off for docker calls alone.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / git settings.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

case "${HOME:-}" in "$T"/?*) ;; *) fail "HOME='${HOME:-}' is not under $T; refusing to run" ;; esac
export QS_HOME="$T/repo-list-home" QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1 QS_DEV_SUITE=1
mkdir -p "$QS_HOME" "$T/rl-live"
git init -q -b main "$T/rl-live"
LIVE="$(cd "$T/rl-live" && pwd)"
GONE="$LIVE-deleted"
printf '%s\n' "$LIVE" "$GONE" >"$QS_HOME/repos.list"
printf 'QUALITY_SUITE_DIR="%s"\n' "$SUITE" >"$LIVE/.git/hooks/quality-suite.env"

# lib CODE: run CODE in a shell that has loaded the docker library. Returns its status.
lib() { QUALITY_SUITE_DIR="$SUITE" bash -c '. "$QUALITY_SUITE_DIR/scripts/qs-docker-lib.sh"; '"$1"; }

out="$(lib qs_repos)"
[ "$out" = "$LIVE" ] && ok "qs_repos prints the live repository as listed" || fail "qs_repos: '$out'"

bash "$SUITE/scripts/qs-update.sh" --status >"$T/rl-status.log" 2>&1 || fail "status: $(cat "$T/rl-status.log")"
grep -qxF "  $LIVE" "$T/rl-status.log" && ok "--status: the live repository and its suite" ||
	fail "status: $(cat "$T/rl-status.log")"
grep -qF "  $GONE  (missing" "$T/rl-status.log" && ok "--status: the deleted repository is reported" ||
	fail "status: $(cat "$T/rl-status.log")"

git -C "$T/rl-live" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m "chore: base" || fail "base commit"
printf 'a\n' >"$LIVE/a.txt"
git -C "$T/rl-live" add a.txt
out="$(lib "qs_changed_files '$LIVE' --cached | tr '\\0' '\\n'")"
[ "$out" = a.txt ] && ok "qs_changed_files takes the folder of the repository" || fail "qs_changed_files: '$out'"

bash "$SUITE/scripts/qs-update.sh" --yes --lazy >"$T/rl-update.log" 2>&1 || fail "update: $(cat "$T/rl-update.log")"
grep -q 're-pointed 1 repository' "$T/rl-update.log" && [ -e "$LIVE/.git/hooks/pre-commit" ] &&
	ok "update: the listed repository is re-pointed" || fail "update: $(cat "$T/rl-update.log")"

# ---- a build of this version keeps the image an installed repository still uses
: "${FAKE_DOCKER_DIR:?the fake docker is required}"
mkdir -p "$FAKE_DOCKER_DIR" "$T/rl-old-suite"
# why: with path conversion off a Windows python gets /tmp/... untouched and would keep its images in
# another folder than this shell
! command -v cygpath >/dev/null 2>&1 || FAKE_DOCKER_DIR="$(cygpath -m "$FAKE_DOCKER_DIR")"
printf '1.0.0\n' >"$T/rl-old-suite/VERSION"
printf 'QUALITY_SUITE_DIR="%s"\n' "$(cd "$T/rl-old-suite" && pwd)" >"$LIVE/.git/hooks/quality-suite.env"
USED="$FAKE_DOCKER_DIR/code-quality-suite@1.0.0.json" UNUSED="$FAKE_DOCKER_DIR/code-quality-suite@0.9.0.json"
for img in "$USED" "$UNUSED"; do
	printf '{"labels": {"org.opencontainers.image.title": "code-quality-suite"}}' >"$img"
done
V="$(tr -d '[:space:]' <"$SUITE/VERSION")"
bash "$SUITE/scripts/build-image.sh" "$SUITE" "code-quality-suite:$V" >"$T/rl-build.log" 2>&1 ||
	fail "build: $(cat "$T/rl-build.log")"
[ -f "$USED" ] && ok "build: the image a listed repository uses is kept" || fail "used image removed: $(cat "$T/rl-build.log")"
[ ! -f "$UNUSED" ] && ok "build: an unused older image is removed" || fail "unused image kept: $(cat "$T/rl-build.log")"

# ---- loading the docker library on the way leaves path conversion on for the rest of the command
printf '{}' >"$LIVE/.quality-rules.json"
rm -f "$LIVE/.git/quality-suite/policy.env" "$LIVE/.git/quality-suite/suite-version"
printf 'x\n' >"$T/rl-msg"
# after FUNCTION-CALL: run it in the live repository, then tell whether git still reads a shell path.
after() {
	(cd "$LIVE" && QUALITY_SUITE_DIR="$SUITE" bash -c 'unset MSYS_NO_PATHCONV
		. "$QUALITY_SUITE_DIR/scripts/git-flow-lib.sh"; . "$QUALITY_SUITE_DIR/scripts/rama/core.sh"
		'"$1"' >/dev/null 2>&1; git hash-object "$0" >/dev/null && echo "${MSYS_NO_PATHCONV:-on}"' "$T/rl-msg" 2>&1)
}
# why: each call is expanded by the inner shell, in the live repository
# shellcheck disable=SC2016
for call in qs_suite_stamp_check qs_policy_load 'engine "$PWD" policy'; do
	out="$(after "$call")"
	[ "$out" = on ] && ok "$call: later git calls still read shell paths" || fail "$call: '$out'"
done

# ---- the docker library turns path conversion off for docker alone
mkdir -p "$T/rl-bin"
# why: the fake docker expands the variable when it runs
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\necho "${MSYS_NO_PATHCONV:-on}"\n' >"$T/rl-bin/docker"
chmod +x "$T/rl-bin/docker"
want=on
! command -v cygpath >/dev/null 2>&1 || want=1
# why: expanded by the inner shell, after it has loaded the library
# shellcheck disable=SC2016
out="$(unset MSYS_NO_PATHCONV && PATH="$T/rl-bin:$PATH" lib 'echo "$(docker) $(docker | cat) ${MSYS_NO_PATHCONV:-on}"')"
[ "$out" = "$want $want on" ] && ok "docker alone runs with path conversion off" || fail "conversion: '$out'"
