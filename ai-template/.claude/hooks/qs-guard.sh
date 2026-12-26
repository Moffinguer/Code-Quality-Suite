#!/usr/bin/env bash
# qs-guard.sh - run the PreToolUse guard (qs_guard.py) with the first Python 3 of the PATH.
# The hook JSON is read from stdin. Exit 2 refuses the call; a guard that cannot run warns and
# lets it pass.
dir="${BASH_SOURCE[0]%/*}"
# why: the PATH is read with the builtin `hash`, a subshell costs tens of ms in Git Bash; the
# WindowsApps entry may be the Microsoft Store placeholder, so it comes last
py="" stub=""
for name in python3 python py; do
	hash "$name" 2>/dev/null || continue
	case "${BASH_CMDS[$name]}" in
	*/WindowsApps/*) stub="${stub:-${BASH_CMDS[$name]}}" ;;
	*)
		py="${BASH_CMDS[$name]}"
		break
		;;
	esac
done
py="${py:-$stub}"
# why: python exits 2, which would refuse every call, when it cannot open the script
if [ -z "$py" ] || [ ! -f "$dir/qs_guard.py" ]; then
	printf '{"systemMessage": "qs-guard did not run (no Python 3, or qs_guard.py is missing)"}\n'
	exit 0
fi
exec "$py" -IB "$dir/qs_guard.py"
