#!/usr/bin/env bash
# qs-link.sh - link helpers (symlink, junction, copy) shared by install.sh and the shared-config
# scripts. Sourced by qs-common.sh; defines functions only and changes no shell option.
#   QS_LINK_MODE  forces a mode: symlink | junction | copy (default: auto = try in that order)
# (cmd is called as `cmd /c` with MSYS2_ARG_CONV_EXCL, which keeps `/c` and `/J` unconverted.)
# Never makes hardlinks (an editor or `mv` that rewrites a file breaks them silently).

# _qs_win: tell whether this shell runs on Windows (Git Bash, MSYS, Cygwin).
# Arguments: none. Return value: 0 on Windows, 1 elsewhere.
_qs_win() {
	case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; esac
	return 1
}

# _qs_winpath PATH: print PATH in the form cmd.exe reads (C:\...), or PATH unchanged elsewhere.
# Arguments: $1 a path. Return value: 0.
_qs_winpath() {
	if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

# _qs_is_junction DST: tell whether DST is an NTFS junction (a directory reparse point).
# Arguments: $1 a path. Return value: 0 when it is a junction, 1 otherwise (always 1 off Windows).
_qs_is_junction() {
	_qs_win || return 1
	[ -d "$1" ] || return 1
	local parent name
	parent="$(cd "$(dirname "$1")" && pwd)" || return 1
	name="$(basename "$1")"
	MSYS2_ARG_CONV_EXCL='*' cmd /c dir /AL "$(_qs_winpath "$parent")" 2>/dev/null |
		grep -F '<JUNCTION>' | grep -qF " $name "
}

# qs_link SRC DST: make DST point at SRC, replacing whatever DST was (through qs_unlink).
# Arguments: $1 existing file or folder; $2 the link path (parent folders are created).
# Environment: QS_LINK_MODE forces symlink, junction or copy. Auto tries a symlink, then (Windows,
# folders) a junction, then a copy; a forced mode that fails is an error (no silent fallback).
# Return value: 0 when DST exists afterwards; 1 when SRC is missing or the mode failed.
qs_link() {
	local src="$1" dst="$2" mode="${QS_LINK_MODE:-auto}"
	[ -e "$src" ] || return 1
	mkdir -p "$(dirname "$dst")"
	qs_unlink "$dst"
	case "$mode" in auto | symlink | junction | copy) ;; *) return 1 ;; esac
	if [ "$mode" = auto ] || [ "$mode" = symlink ]; then
		if _qs_win; then
			MSYS=winsymlinks:nativestrict ln -s "$src" "$dst" 2>/dev/null && return 0
		else
			ln -s "$src" "$dst" 2>/dev/null && return 0
		fi
		[ "$mode" = symlink ] && return 1
	fi
	if [ "$mode" = auto ] || [ "$mode" = junction ]; then
		if _qs_win && [ -d "$src" ]; then
			MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J "$(_qs_winpath "$dst")" "$(_qs_winpath "$src")" >/dev/null 2>&1 && return 0
		fi
		[ "$mode" = junction ] && return 1
	fi
	cp -R "$src" "$dst"
}

# qs_unlink DST: remove a link or a copy without ever touching what a link points at.
# Arguments: $1 the path. Return value: 0 (also when DST does not exist).
# why: an old Git Bash `rm -rf` follows a junction and deletes the target's contents, so a
# junction is removed with cmd `rmdir` (which removes only the junction itself).
qs_unlink() {
	local dst="$1"
	# why junction first: Git Bash reports a junction as a symlink too, and rm would not remove it
	if _qs_is_junction "$dst"; then
		MSYS2_ARG_CONV_EXCL='*' cmd /c rmdir "$(_qs_winpath "$dst")" >/dev/null 2>&1 || true
	elif [ -L "$dst" ]; then
		rm -f "$dst"
	elif [ -e "$dst" ]; then
		rm -rf "$dst"
	fi
	return 0
}

# qs_link_state DST: print how DST is stored.
# Arguments: $1 the path. Return value: 0; stdout is one of symlink | junction | copy | broken | missing.
# broken = a link whose target no longer exists.
qs_link_state() {
	local dst="$1"
	if _qs_is_junction "$dst"; then
		echo junction
	elif [ -L "$dst" ]; then
		[ -e "$dst" ] && echo symlink || echo broken
	elif [ -e "$dst" ]; then
		echo copy
	else
		echo missing
	fi
}
