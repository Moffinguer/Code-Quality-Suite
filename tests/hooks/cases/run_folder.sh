#!/usr/bin/env bash
# Case: every run has a folder of its own, so two gates in one checkout do not mix their files;
# folders of dead runs are removed; images are built without the lock, and a stale lock is taken
# over by one waiter only. Uses the fake docker with a shim that makes two processes meet.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash
STATE="$CASE_REPO/.git/quality-suite"

mkdir -p "$T/rf-bin"
REAL_DOCKER="$(command -v docker)"
export REAL_DOCKER
# why: with BARRIER set, two gate runs (or two layer builds) wait for each other, so they overlap
cat >"$T/rf-bin/docker" <<'SHIM'
#!/usr/bin/env bash
# meet - wait (30 s at most) until two processes reached this point.
meet() {
	: >"$BARRIER/$$"
	for _ in $(seq 1 300); do
		[ "$(find "$BARRIER" -type f | wc -l)" -ge 2 ] && return 0
		sleep 0.1
	done
}
if [ -n "${BARRIER:-}" ]; then
	case "$1 ${!#}" in
	"run run") meet ;;
	"build -")
		[ ! -d "$QS_HOME/image.lock" ] || : >"$BARRIER.locked"
		meet
		;;
	esac
fi
exec "$REAL_DOCKER" "$@"
SHIM
chmod +x "$T/rf-bin/docker"

# no_run_folders WHAT: fail when a run folder is left in the state folder.
no_run_folders() {
	local left
	left="$(find "$STATE" -maxdepth 1 -name 'run-*')"
	[ -z "$left" ] && ok "$1: no run folder left" || fail "$1: left $left"
}

printf 'def one(:\n  pass\n' >first.py
printf 'def two(:\n  pass\n' >second.py
# the tools are installed before, so that the two gates only meet at the analysis
"$SUITE/scripts/qs-run.sh" --check first.py >/dev/null 2>&1 || true
mkdir -p "$T/rf-gates"
BARRIER="$T/rf-gates" PATH="$T/rf-bin:$PATH" "$SUITE/scripts/qs-run.sh" --check first.py >"$T/rf-one.log" 2>&1 &
a=$!
BARRIER="$T/rf-gates" PATH="$T/rf-bin:$PATH" "$SUITE/scripts/qs-run.sh" --check second.py >"$T/rf-two.log" 2>&1 &
b=$!
wait "$a" && fail "first gate passed: $(cat "$T/rf-one.log")"
wait "$b" && fail "second gate passed: $(cat "$T/rf-two.log")"
[ "$(find "$T/rf-gates" -type f | wc -l)" = 2 ] && ok "the two gates ran at once" || fail "the gates did not meet"
grep -q 'first\.py' "$T/rf-one.log" && ! grep -q 'second\.py' "$T/rf-one.log" &&
	grep -q 'second\.py' "$T/rf-two.log" && ! grep -q 'first\.py' "$T/rf-two.log" &&
	ok "each gate reports its own file" || fail "mixed: $(cat "$T/rf-one.log" "$T/rf-two.log")"
no_run_folders "two gates"
rm -f first.py second.py

# leftovers: a dead process goes, a live one stays unless it is too old to be that process
sleep 60 &
live=$!
sleep 60 &
old=$!
mkdir -p "$STATE/run-999999" "$STATE/run-$live" "$STATE/run-$old"
touch -t 202001010000 "$STATE/run-$old"
git checkout -q -b 9.9.9/1/topic
case_commit ok.py 'X = 1' "feat: add ok"
[ ! -e "$STATE/run-999999" ] && ok "folder of a dead process removed" || fail "dead folder kept"
[ -d "$STATE/run-$live" ] && ok "folder of a live process kept" || fail "live folder removed"
[ ! -e "$STATE/run-$old" ] && ok "old folder of a reused pid removed" || fail "old folder kept"
kill "$live" "$old" 2>/dev/null || true
rm -rf "$STATE/run-$live"
git push -q origin 9.9.9/1/topic >"$T/rf-push.log" 2>&1 || fail "push: $(cat "$T/rf-push.log")"
no_run_folders "commit and push"

# an EXIT trap that the script already has still runs
out="$(bash -c 'set -euo pipefail; . "$1/scripts/qs-common.sh"; trap "echo kept" EXIT; qs_run_dir_open "$2"; echo "$QS_RUN_DIR"' \
	_ "$SUITE" "$STATE")"
dir="$(sed -n 1p <<<"$out")"
[ "$(sed -n 2p <<<"$out")" = kept ] && [ ! -e "$dir" ] && ok "earlier EXIT trap kept, folder removed" || fail "trap: $out"

# two waiters find the same stale lock at the same moment: they hold it one after the other
export QUALITY_SUITE_DIR="$SUITE"
mkdir -p "$QS_HOME/image.lock" "$T/rf-lock"
echo 999999 >"$QS_HOME/image.lock/pid"
date +%s >"$QS_HOME/image.lock/since"
# why: both waiters see the lock stale before either acts, and the one with DELAY acts late, on what
# it saw, after the other has taken over
cat >"$T/rf-waiter.sh" <<'WAIT'
set -euo pipefail
. "$QUALITY_SUITE_DIR/scripts/qs-docker-lib.sh"
met=0
# kill -0 PID: the first liveness test of the stale owner waits for the other waiter.
kill() {
	if [ "$met" = 0 ] && [ "$2" = 999999 ]; then
		met=1
		: >"$T/rf-lock/$$"
		while [ "$(find "$T/rf-lock" -type f | wc -l)" -lt 2 ]; do sleep 0.1; done
		sleep "$DELAY"
	fi
	builtin kill "$@"
}
qs_lock
echo "in $DELAY" >>"$T/rf-order"
sleep 2
echo "out $DELAY" >>"$T/rf-order"
qs_unlock
WAIT
DELAY=0 timeout 60 bash "$T/rf-waiter.sh" 2>"$T/rf-w0.log" &
a=$!
DELAY=1 timeout 60 bash "$T/rf-waiter.sh" 2>"$T/rf-w1.log" &
b=$!
wait "$a" && wait "$b" || fail "waiter failed: $(cat "$T/rf-w0.log" "$T/rf-w1.log")"
[ "$(cut -d' ' -f1 "$T/rf-order" | tr '\n' ' ')" = "in out in out " ] &&
	ok "one waiter at a time after a stale lock" || fail "both held the lock: $(cat "$T/rf-order")"
grep -q 'waiting' "$T/rf-w1.log" && ok "the other waiter says that it waits" || fail "no waiting message"
[ ! -e "$QS_HOME/image.lock" ] && ok "lock released" || fail "lock left"

# the limit of parallel processes reaches the container, from the settings file or the environment
printf 'QS_JOBS="3"\n' >"$T/rf-jobs.env"
# shellcheck disable=SC2016 # why: expanded by the inner shell
env -u QS_JOBS bash -c '. "$1/scripts/qs-docker-lib.sh"; qs_env_file "$2" "$3"' _ "$SUITE" "$T/rf-jobs.env" "$T/rf-jobs.out" >/dev/null
grep -qx 'QS_JOBS=3' "$T/rf-jobs.out" && ok "QS_JOBS of quality-suite.env passed" || fail "env file: $(cat "$T/rf-jobs.out")"
# shellcheck disable=SC2016 # why: expanded by the inner shell
QS_JOBS=5 bash -c '. "$1/scripts/qs-docker-lib.sh"; qs_env_file /dev/null "$2"' _ "$SUITE" "$T/rf-jobs.out" >/dev/null
grep -qx 'QS_JOBS=5' "$T/rf-jobs.out" && ok "QS_JOBS of the environment passed" || fail "env file: $(cat "$T/rf-jobs.out")"

# the CI check lists its files in a folder of its own too, and passes the limit on
rm -f "$FAKE_DOCKER_DIR/calls.log"
QS_JOBS=2 QUALITY_SUITE_DIR="$SUITE" "$SUITE/scripts/ci-check.sh" HEAD~1 >"$T/rf-ci.log" 2>&1 || fail "ci-check: $(cat "$T/rf-ci.log")"
grep -q 'QS_FILES_FROM=/qs-state/run-[0-9]*/files\.lst -e QS_JOBS=2' "$FAKE_DOCKER_DIR/calls.log" &&
	ok "ci-check: own list, QS_JOBS passed" || fail "ci-check: $(cat "$FAKE_DOCKER_DIR/calls.log")"
[ ! -e "$STATE/files.lst" ] && ok "ci-check: no shared list" || fail "ci-check: shared list written"
no_run_folders "ci-check"

# two installs at once: built without the lock, and the second publication keeps the first tools
export QUALITY_SUITE_IMAGE=qs-run_folder:t
# lib CODE: run CODE with the docker library loaded.
lib() { bash -c 'set -euo pipefail; . "$QUALITY_SUITE_DIR/scripts/qs-docker-lib.sh"; eval "$1"' _ "$1"; }
lib qs_ensure_image >/dev/null 2>&1 || fail "ensure image"
mkdir -p "$T/rf-build"
BARRIER="$T/rf-build" PATH="$T/rf-bin:$PATH" lib 'qs_install_langs python' >"$T/rf-b1.log" 2>&1 &
a=$!
BARRIER="$T/rf-build" PATH="$T/rf-bin:$PATH" lib 'qs_install_langs shell' >"$T/rf-b2.log" 2>&1 &
b=$!
wait "$a" && wait "$b" || fail "install failed: $(cat "$T/rf-b1.log" "$T/rf-b2.log")"
[ ! -e "$T/rf-build.locked" ] && ok "tools built without the lock" || fail "lock held during a build"
# shellcheck disable=SC2016 # why: expanded by the shell that lib starts
langs="$(lib 'qs_label "$QUALITY_SUITE_IMAGE" qs.langs')"
grep -qw python <<<"$langs" && grep -qw shell <<<"$langs" && ok "both installs are in the image" || fail "lost tools: $langs"
[ -z "$(find "$FAKE_DOCKER_DIR" -name '*tmp-*')" ] && ok "no temporary tag left" || fail "temporary tags left"
