#!/usr/bin/env bash
# Case: installers (7.2.0 platform/installers, PL8-PL10): bash 5 is required on macOS (nothing is
# installed otherwise); install through bootstrap works with spaces and accents in every path and
# with core.autocrlf=true; pre-commit marks shebang files 100755.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

export QS_SKIP_IMAGE=1 QS_SKIP_RULES_UPGRADE=1
export QS_SHARED_HOME="$T/inst-shared"

# mkrepo DIR: an empty repository with an identity. Arguments: $1 folder. Return value: 0.
mkrepo() {
	git init -q -b main "$1"
	git -C "$1" config user.email t@example.com
	git -C "$1" config user.name tester
}

# ---- macOS with bash 3.2: every installer stops with the brew command and installs nothing
mkrepo "$T/old-bash"
# refused LABEL COMMAND...: run COMMAND as on macOS with bash 3 and check that it stops.
# Arguments: $1 label, the rest the command. Return value: 0; fails the case otherwise.
refused() {
	local label="$1" out rc=0
	shift
	out="$(QS_TEST_OS=Darwin QS_TEST_BASH_MAJOR=3 QS_HOME="$T/old-home" bash "$@" 2>&1)" || rc=$?
	[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'brew install bash' && ok "bash 3 on macOS: $label refused" ||
		fail "$label: status $rc, $out"
}
refused install.sh "$SUITE/install.sh" "$T/old-bash"
refused bootstrap.sh "$SUITE/bootstrap.sh" "$T/old-bash"
refused qs-init.sh "$SUITE/scripts/qs-init.sh" "$T/old-new"
refused setup-global.sh "$SUITE/git-integration/setup-global.sh" "$SUITE"
[ ! -e "$T/old-bash/.git/hooks/quality-suite.env" ] && [ ! -e "$T/old-bash/.gitattributes" ] &&
	[ ! -e "$T/old-home" ] && [ ! -e "$T/old-new" ] && ok "bash 3 on macOS: nothing installed" ||
	fail "something was installed with bash 3"
# accepts OS MAJOR: check that the version test passes. Arguments: $1 uname, $2 major. Return value: 0.
accepts() {
	QS_TEST_OS="$1" QS_TEST_BASH_MAJOR="$2" bash -c '. "$1/scripts/require-bash.sh"; qs_require_bash' _ "$SUITE" &&
		ok "$1 with bash $2 accepted" || fail "$1 with bash $2 refused"
}
accepts Darwin 5
accepts Linux 4

# ---- spaces and accents everywhere, core.autocrlf=true: suite, HOME, QS_HOME and repository
unset QS_DEV_SUITE
BASE="$T/mi carpeta ó"
mkdir -p "$BASE/casa"
export HOME="$BASE/casa" QS_HOME="$BASE/qs home" QS_SHARED_HOME="$BASE/compartida ñ"
git config --global core.autocrlf true
CK="$BASE/la suite"
git clone -q "$SUITE" "$CK" 2>/dev/null || fail "cannot clone the suite"
R="$BASE/mi repo"
mkrepo "$R"
# why: a relative path, as typed by the user; the launcher must not change folder
(cd "$BASE" && "$CK/bootstrap.command" "mi repo") >"$T/inst.log" 2>&1 ||
	fail "bootstrap.command with spaces: $(cat "$T/inst.log")"
n=0
for h in pre-commit pre-push prepare-commit-msg commit-msg pre-rebase pre-merge-commit post-checkout post-commit reference-transaction; do
	[ -x "$R/.git/hooks/$h" ] && n=$((n + 1))
done
[ "$n" = 9 ] && [ -f "$R/.git/hooks/quality-suite.env" ] && git -C "$R" config alias.np >/dev/null &&
	ok "space and accent: 9 hooks, env and aliases" || fail "space and accent: $n hooks"

# why -U: without it grep drops the CR of each line on Windows
crlf="$(cd "$CK" && grep -rlU "$(printf '\r')" hooks scripts git-integration install.sh bootstrap.sh bootstrap.command 2>/dev/null || true)"
[ -z "$crlf" ] && ok "autocrlf: hooks and scripts keep LF" || fail "autocrlf: CRLF in $crlf"
grep -qU "$(printf '\r')" "$CK/bootstrap.bat" && ok "autocrlf: bootstrap.bat keeps CRLF" || fail "bootstrap.bat without CRLF"
PIN="$(sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$R/.git/hooks/quality-suite.env")"
[ "$PIN" != "$CK" ] && ! grep -qU "$(printf '\r')" "$PIN/hooks/pre-commit" && ok "autocrlf: pinned copy keeps LF" ||
	fail "pinned copy: $PIN"

# ---- pre-commit marks shebang files (and only them) as executable
printf '#!/usr/bin/env bash\necho hi\n' >"$R/mi tool"
printf 'plain\n' >"$R/notes.txt"
chmod -x "$R/mi tool"
git -C "$R" add "mi tool" notes.txt
git -C "$R" commit -q -m "feat: add tool" >"$T/commit.log" 2>&1 || fail "commit blocked: $(cat "$T/commit.log")"
git -C "$R" ls-files -s -- "mi tool" | grep '^100755 ' >/dev/null && ok "shebang file committed as 100755" || fail "shebang file is not 100755"
git -C "$R" ls-files -s -- notes.txt | grep '^100644 ' >/dev/null && ok "other files stay 100644" || fail "notes.txt changed mode"
printf '#!/usr/bin/env bash\necho off\n' >"$R/off"
chmod -x "$R/off"
git -C "$R" -c core.fileMode=false add off
QS_EXEC_BITS=0 git -C "$R" -c core.fileMode=false commit -q -m "feat: add off" >"$T/commit.log" 2>&1 ||
	fail "commit blocked: $(cat "$T/commit.log")"
git -C "$R" ls-files -s -- off | grep '^100644 ' >/dev/null && ok "QS_EXEC_BITS=0 leaves the mode" || fail "QS_EXEC_BITS=0 ignored"
git config --global --unset core.autocrlf
