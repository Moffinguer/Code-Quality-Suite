#!/usr/bin/env bash
# portability-check.sh - flag shell that does not run the same on Linux, macOS (BSD tools) and
# Git Bash: BSD-incompatible `sed -i`, GNU-only tool flags. Bash 5 is required on macOS (Homebrew),
# so bash 4 features are NOT flagged unless --bash3 is given.
#   portability-check.sh [--bash3] [PATH...]   default PATH: scripts hooks tests (under the repo)
# A line is accepted when it, or the line right above it, carries a `# why:` comment.
# Exit: 0 clean, 1 findings (printed as `file:line: message`), 2 usage error.
# why: the rules below are regular expressions, single-quoted on purpose
# shellcheck disable=SC2016
set -uo pipefail

# Rules: "<ERE> => <message>" matched per line of every shell file.
RULES=(
	'(^|[^[:alnum:]_-])sed +([^|;&]* +)?-[A-Za-z]*i( |$) => sed -i needs a suffix on BSD/macOS: use sed -i.bak ... && rm -f file.bak'
	'readlink +(-[A-Za-z]+ +)*-[A-Za-z]*f => readlink -f is GNU-only: use cd/pwd -P or qs_native_path'
	'grep +(-[A-Za-z]+ +)*-[A-Za-z]*P => grep -P is GNU-only: use grep -E'
	'stat +(-[A-Za-z]+ +)*-c => stat -c is GNU-only: use git or a portable test'
	'date +(-[A-Za-z]+ +)*(-d( |$)|--date) => date -d is GNU-only: compute the date with git or python'
)
BASH3_RULES=(
	'declare +-[A-Za-z]*A => declare -A needs bash 4'
	'(^|[^[:alnum:]_])(mapfile|readarray)( |$) => mapfile/readarray need bash 4'
	'\$\{[A-Za-z_0-9]+(,,|\^\^)\} => ${x,,} and ${x^^} need bash 4'
	'[|]& => pipe-and (|&) needs bash 4'
	'&>> => &>> needs bash 4'
)

# usage: print the header of this script to stderr and exit 2.
usage() {
	sed -n '2,7p' "$0" >&2
	exit 2
}

# scan_file FILE: print the findings of FILE; sets FOUND=1 when there is any.
# Arguments: FILE path of a shell file. Return value: 0.
scan_file() {
	local file="$1" n=0 prev="" line rule re msg
	while IFS= read -r line || [ -n "$line" ]; do
		n=$((n + 1))
		case "$line" in
		*"# why:"*) prev="$line" && continue ;;
		esac
		case "$prev" in
		*"# why:"*) prev="$line" && continue ;;
		esac
		prev="$line"
		[[ $line =~ ^[[:space:]]*# ]] && continue
		for rule in "${ACTIVE[@]}"; do
			re="${rule%% => *}"
			msg="${rule#* => }"
			if [[ $line =~ $re ]]; then
				printf '%s:%s: %s\n' "$file" "$n" "$msg"
				FOUND=1
			fi
		done
	done <"$file"
}

ACTIVE=("${RULES[@]}")
PATHS=()
for a in "$@"; do
	case "$a" in
	--bash3) ACTIVE+=("${BASH3_RULES[@]}") ;;
	-h | --help) usage ;;
	-*) usage ;;
	*) PATHS+=("$a") ;;
	esac
done
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "${#PATHS[@]}" -eq 0 ]; then PATHS=("$ROOT/scripts" "$ROOT/hooks" "$ROOT/tests"); fi
FOUND=0
self="$(basename "$0")"
while IFS= read -r f; do
	[ "$(basename "$f")" = "$self" ] && continue
	first="$(head -c 64 "$f" | head -n 1)"
	case "$f:$first" in
	*.sh:* | *:"#!"*sh*) scan_file "$f" ;;
	esac
done < <(find "${PATHS[@]}" -type f 2>/dev/null | sort)
exit "$FOUND"
