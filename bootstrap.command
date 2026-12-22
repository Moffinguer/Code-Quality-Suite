#!/usr/bin/env bash
# bootstrap.command - double-click launcher for macOS: runs bootstrap.sh. Started without
# arguments (a double click) it asks for the repository (a folder can be dragged onto the
# window). Arguments: the ones of bootstrap.sh. Errors: the exit status of bootstrap.sh.
# why: no `cd` to the suite folder, so a relative path stays relative to where you called it
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ "$#" -eq 0 ]; then
	# why: no -r, a dragged folder arrives with its spaces escaped by backslashes
	# shellcheck disable=SC2162
	read -p "Git URL or repository folder: " src || exit 1
	set -- "$src"
fi
exec bash "$HERE/bootstrap.sh" "$@"
