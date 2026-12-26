#!/usr/bin/env bash
# The life cycle of the nightly line: git nightly (state), --crear, --descartar and --cerrar. The
# line is born from develop, only one exists, every OT is promoted or dropped, and only a human at
# a terminal drops an OT or closes the line.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# on_terminal ANSWER COMMAND...: run COMMAND with a controlling terminal of its own and type ANSWER
# at its '[y/N]' question. Prints what the terminal showed. Returns: the status of COMMAND.
on_terminal() {
	python3 - "$@" <<'PY'
import os, pty, sys

answer, argv = sys.argv[1], sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(argv[0], argv)
seen, typed = b"", False
while True:
    try:
        chunk = os.read(fd, 1024)
    except OSError:
        break
    if not chunk:
        break
    seen += chunk
    if not typed and b"[y/N]" in seen:
        os.write(fd, (answer + "\n").encode())
        typed = True
sys.stdout.write(seen.decode(errors="replace"))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
}

# no_terminal COMMAND...: run COMMAND without a controlling terminal. Returns: its status.
no_terminal() {
	python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:], stdin=subprocess.DEVNULL, start_new_session=True).returncode)' "$@"
}

# refs: a fingerprint of every local branch and every branch of origin.
refs() { { git for-each-ref refs/heads && git ls-remote --heads origin; } | sha1sum; }

case_sandbox squash
V=9.0.0
git np "$V" >/dev/null && git checkout -q develop || fail "life: version tree $V"

out="$(git nightly 2>&1)" && grep -q 'no nightly line is open' <<<"$out" &&
	ok "life: state without a line" || fail "life: state: $out"
out="$(git nightly --crear 2>&1)" || fail "life: create: $out"
case_local_has nightly/ORIGINAL && case_on_origin nightly/ORIGINAL &&
	[ "$(git rev-parse nightly/ORIGINAL)" = "$(git rev-parse origin/develop)" ] &&
	ok "life: --crear starts the line at develop and publishes it" || fail "life: create result: $out"
before="$(refs)"
out="$(git nightly --crear 2>&1)" && fail "life: a second line was created"
[ "$(refs)" = "$before" ] && grep -q 'already exists' <<<"$out" &&
	ok "life: a second line is refused" || fail "life: second: $out"
git branch -q -D nightly/ORIGINAL
git nightly --crear >/dev/null 2>&1 && fail "life: created over the line on origin"
ok "life: a line that is only on origin also refuses --crear"
git branch -q nightly/ORIGINAL origin/nightly/ORIGINAL

git checkout -q nightly/ORIGINAL && git np exp1 >/dev/null && git nr feat >/dev/null || fail "life: exp1 tree"
case_commit a.py 'A = 1' "feat: add a"
git push -q origin nightly/exp1/feat 2>/dev/null || fail "life: push exp1"
git checkout -q nightly/ORIGINAL && git np exp2 >/dev/null || fail "life: exp2 tree"
git checkout -q develop
before="$(refs)"
out="$(git nightly 2>&1)" || fail "life: state: $out"
grep -q 'born from develop at' <<<"$out" && grep -q 'exp1: 1 commit(s)' <<<"$out" &&
	grep -q 'feat: add a (nightly/exp1/feat)' <<<"$out" && grep -q -- '--descartar exp2' <<<"$out" &&
	[ "$(refs)" = "$before" ] &&
	ok "life: state shows base, age, each OT and what is left, and changes nothing" || fail "life: state: $out"

out="$(on_terminal y git nightly --cerrar)" && fail "life: closed with undecided OTs"
grep -q 'undecided OT(s): exp1, exp2' <<<"$out" && [ "$(refs)" = "$before" ] &&
	ok "life: close refused while OTs are undecided, and names them" || fail "life: undecided: $out"

out="$(no_terminal git nightly --descartar exp1 --yes 2>&1)" && fail "life: dropped without a terminal"
grep -q 'only a human' <<<"$out" && [ "$(refs)" = "$before" ] &&
	ok "life: drop refused without a terminal, even with --yes" || fail "life: no terminal: $out"
out="$(on_terminal n git nightly --descartar exp1)" && fail "life: dropped after a no"
[ "$(refs)" = "$before" ] && ok "life: answering no drops nothing" || fail "life: no: $out"
out="$(on_terminal y git nightly --descartar exp1)" || fail "life: drop: $out"
case_local_has unmerged/nightly/exp1/feat && case_on_origin unmerged/nightly/exp1/feat &&
	case_on_origin unmerged/nightly/exp1/ORIGINAL && ! case_local_has nightly/exp1/feat &&
	! case_on_origin nightly/exp1/feat && ! case_on_origin nightly/exp1/ORIGINAL &&
	ok "life: a dropped OT is kept under unmerged/, locally and on origin" || fail "life: drop result: $out"

out="$(on_terminal y git nightly --descartar exp2)" || fail "life: drop exp2: $out"

git checkout -q nightly/ORIGINAL && case_commit b.py 'B = 1' "feat: add b"
git checkout -q develop
before="$(refs)"
out="$(on_terminal y git nightly --cerrar)" && fail "life: closed with commits that are not in develop"
grep -q 'not in develop' <<<"$out" && [ "$(refs)" = "$before" ] &&
	ok "life: close refused while the base has commits that are not in develop" || fail "life: extra: $out"
git update-ref refs/heads/nightly/ORIGINAL origin/nightly/ORIGINAL

before="$(refs)"
out="$(no_terminal git nightly --cerrar --yes 2>&1)" && fail "life: closed without a terminal"
grep -q 'only a human' <<<"$out" && [ "$(refs)" = "$before" ] &&
	ok "life: close refused without a terminal" || fail "life: close no terminal: $out"
out="$(on_terminal y git nightly --cerrar)" || fail "life: close: $out"
! case_local_has nightly/ORIGINAL && ! case_on_origin nightly/ORIGINAL &&
	ok "life: close deletes the line locally and on origin, through the hooks" || fail "life: close result: $out"
git nightly --crear >/dev/null 2>&1 && case_on_origin nightly/ORIGINAL &&
	ok "life: the next line is born again from develop" || fail "life: reopen"
