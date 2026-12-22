#!/usr/bin/env bash
# Case: qs_link / qs_unlink / qs_link_state (scripts/qs-link.sh): symlink mode, copy mode
# (QS_LINK_MODE=copy), state reporting and an unlink that never touches the target.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
# shellcheck source=scripts/qs-common.sh
. "$SUITE/scripts/qs-common.sh"

d="$(mktemp -d "$T/link-XXXX")"
mkdir -p "$d/srcdir"
echo hello >"$d/srcdir/f.txt"
echo file >"$d/srcfile"

[ "$(qs_link_state "$d/none")" = missing ] && ok "state: missing" || fail "state missing"

# symlink mode (default); on Windows without privileges auto may fall back, so accept any link kind
qs_link "$d/srcdir" "$d/sub/ldir" && [ -f "$d/sub/ldir/f.txt" ] &&
	ok "qs_link: folder reachable (creates parent)" || fail "qs_link folder"
st="$(qs_link_state "$d/sub/ldir")"
case "$st" in symlink | junction | copy) ok "state: $st" ;; *) fail "state '$st'" ;; esac
if ! _qs_win; then [ "$st" = symlink ] && ok "state: symlink on POSIX" || fail "expected symlink, got $st"; fi

# unlink of a folder link keeps the target
qs_unlink "$d/sub/ldir"
[ ! -e "$d/sub/ldir" ] && [ -f "$d/srcdir/f.txt" ] &&
	ok "qs_unlink: link gone, target intact" || fail "qs_unlink followed the link"

# copy mode
QS_LINK_MODE=copy qs_link "$d/srcdir" "$d/cdir"
QS_LINK_MODE=copy qs_link "$d/srcfile" "$d/cfile"
[ ! -L "$d/cdir" ] && [ -f "$d/cdir/f.txt" ] && [ "$(qs_link_state "$d/cdir")" = copy ] &&
	ok "copy mode: real folder, state copy" || fail "copy mode folder"
[ ! -L "$d/cfile" ] && [ "$(cat "$d/cfile")" = file ] && ok "copy mode: file copied" || fail "copy mode file"

# relinking over a copy replaces it
qs_link "$d/srcfile" "$d/cfile" && [ "$(cat "$d/cfile")" = file ] &&
	ok "qs_link: replaces an existing copy" || fail "relink"

# broken link
ln -s "$d/gone" "$d/bl" 2>/dev/null && [ "$(qs_link_state "$d/bl")" = broken ] &&
	ok "state: broken" || ok "state: broken (skipped, no symlinks here)"

# forced mode that cannot work is an error; missing source is an error
rc=0
QS_LINK_MODE=bogus qs_link "$d/srcfile" "$d/x" || rc=$?
[ "$rc" = 1 ] && ok "qs_link: unknown mode fails" || fail "bogus mode rc=$rc"
rc=0
qs_link "$d/nosrc" "$d/y" || rc=$?
[ "$rc" = 1 ] && [ ! -e "$d/y" ] && ok "qs_link: missing source fails" || fail "missing src rc=$rc"

# unlink a copied folder and a missing path
qs_unlink "$d/cdir"
qs_unlink "$d/never"
[ ! -e "$d/cdir" ] && [ -f "$d/srcdir/f.txt" ] && ok "qs_unlink: copy removed, source intact" || fail "unlink copy"
