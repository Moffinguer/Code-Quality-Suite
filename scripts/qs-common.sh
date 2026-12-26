#!/usr/bin/env bash
# qs-common.sh - helpers shared by the suite scripts: tagged messages, ref checks, confirmation,
# run folders.
# Source it; it defines functions only and changes no shell option.
#   QS_TAG  prefix of the messages (set it before calling qs_die / qs_say); default "quality-suite"
# It also loads qs-link.sh (qs_link, qs_unlink, qs_link_state).

# shellcheck source=scripts/qs-link.sh
. "$(dirname "${BASH_SOURCE[0]}")/qs-link.sh"

# qs_die MESSAGE...: print "[<QS_TAG>] <message>" to stderr and exit 1.
# Arguments: the words of the message. Errors: always exits the shell with status 1.
qs_die() {
	echo "[${QS_TAG:-quality-suite}] $*" >&2
	exit 1
}

# qs_say MESSAGE...: print "[<QS_TAG>] <message>" to stdout.
# Arguments: the words of the message. Return value: 0.
qs_say() {
	echo "[${QS_TAG:-quality-suite}] $*"
}

# qs_python: print the name of the first of python3, python, py that runs AND is Python 3 (the
# Windows Store python3 stub exists on Git Bash but fails; Windows often has only `python`).
# Arguments: none. Return value: 0 and the command name on stdout, 1 (nothing printed) if none.
qs_python() {
	local py
	for py in python3 python py; do
		if command -v "$py" >/dev/null 2>&1 &&
			"$py" -c 'import sys; sys.exit(sys.version_info[0] != 3)' >/dev/null 2>&1; then
			printf '%s' "$py"
			return 0
		fi
	done
	return 1
}

# qs_ref_exists REF: tell whether REF names an existing object in the current repository.
# Arguments: $1 a ref or revision (branch, tag, sha, refs/heads/x).
# Return value: 0 when it resolves, 1 otherwise. Never prints.
qs_ref_exists() {
	git rev-parse -q --verify "$1" >/dev/null 2>&1
}

# qs_confirm QUESTION: ask "<QUESTION> [y/N] " on the terminal.
# Arguments: $1 the question. Environment: YES=1 answers yes without asking.
# Return value: 0 for y, Y, s, S, yes or si; 1 for anything else (also when there is no tty).
qs_confirm() {
	[ "${YES:-0}" = 1 ] && return 0
	local r
	printf '%s [y/N] ' "$1" >/dev/tty
	read -r r </dev/tty || r=""
	case "$r" in y | Y | s | S | yes | si) return 0 ;; esac
	return 1
}

# qs_run_dir_open STATE: create the private folder STATE/run-<pid> of this run, for its lists, env
# files and pushed tree, and remove it when the shell exits; folders left by dead runs go first.
# Call it in the script itself (never in $(...)). An EXIT trap already set still runs; a script that
# sets its EXIT trap later must call qs_run_dir_close in it.
# Arguments: $1 the quality-suite state folder. Sets QS_RUN_NAME and QS_RUN_DIR.
# Return value: 0. Errors: those of mkdir.
qs_run_dir_open() {
	local previous state="$1"
	qs_run_dirs_sweep "$state"
	QS_RUN_NAME="run-$$"
	QS_RUN_DIR="$state/$QS_RUN_NAME"
	# why: a folder that already has this name belongs to a dead process whose pid came back
	rm -rf "$QS_RUN_DIR"
	mkdir -p "$QS_RUN_DIR"
	# why: 'trap -p' quotes the command as shell words; 'set --' gives it back as it was
	eval "set -- $(trap -p EXIT)"
	previous="${3:-}"
	# shellcheck disable=SC2064 # why: the previous command is copied now, it expands when it fires
	trap "qs_run_dir_close
$previous" EXIT
}

# qs_run_dir_close: remove the folder of this run.
# Arguments: none (reads QS_RUN_DIR). Return value: 0, also when there is no folder.
qs_run_dir_close() {
	[ -z "${QS_RUN_DIR:-}" ] || rm -rf "$QS_RUN_DIR" || true
}

# qs_run_dirs_sweep STATE: remove the run folders whose process is gone. A folder older than
# QS_RUN_STALE_MIN minutes (default 1440) goes too: its pid may now be another process (Windows).
# Arguments: $1 the quality-suite state folder. Return value: 0.
qs_run_dirs_sweep() {
	local dir pid
	for dir in "$1"/run-*; do
		pid="${dir##*/run-}"
		case "$pid" in '' | *[!0-9]*) continue ;; esac
		if kill -0 "$pid" 2>/dev/null &&
			[ -z "$(find "$dir" -maxdepth 0 -mmin "+${QS_RUN_STALE_MIN:-1440}" 2>/dev/null)" ]; then
			continue
		fi
		rm -rf "$dir" || true
	done
}
