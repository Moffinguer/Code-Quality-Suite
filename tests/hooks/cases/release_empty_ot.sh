#!/usr/bin/env bash
# release_empty_ot (scripts/rama/version.sh): in the squash version release (1) an OT whose only
# change is CHANGELOG.md is not dropped: its changes outside the version section are carried into
# the version CHANGELOG.md; (2) an OT whose squash into '<v>/RELEASE' is empty is refused with a
# clear message, never silently.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# mk_ot OT FILE TEXT [plumb]: on the version ORIGINAL of $V, create the OT ORIGINAL with one commit
# that writes FILE (through integra; with 'plumb', as a commit someone else made, because a final
# branch may not commit CHANGELOG.md) and run the OT release.
mk_ot() {
	local o="$1"
	git checkout -q "$V/ORIGINAL" && git np "$o" >/dev/null && git push -q origin "$V/$o/ORIGINAL" 2>/dev/null || fail "OT $o"
	if [ "${4:-}" = plumb ]; then
		plumb_commit both "$V/$o/ORIGINAL" "$2" "$3" "docs: $2 of $o" >/dev/null
		git checkout -q "$V/$o/ORIGINAL"
	else
		git nr work >/dev/null || fail "nr work in $o"
		case_commit "$2" "$3" "feat: work of $o"
		git integra --yes -m "feat($o): change $2" >/dev/null 2>&1 || fail "integra in $o"
	fi
	out="$(git release --yes 2>&1)" || fail "OT release $o: $out"
}

V=9.9.0
case_sandbox squash
git np "$V" >/dev/null && git push -q origin "$V/ORIGINAL" 2>/dev/null || fail "tree $V"
mk_ot c CHANGELOG.md $'# Changelog\n\nolder note carried by OT c' plumb
mk_ot d d.py 'D = 1'
git checkout -q develop
out="$(git release --version "$V" --yes 2>&1)" || fail "version release failed: $out"
git show "$V/RELEASE:CHANGELOG.md" | grep 'older note carried by OT c' >/dev/null &&
	[ "$(git show "$V/RELEASE:d.py")" = 'D = 1' ] &&
	ok "E1: the changelog-only OT is kept in the version release" || fail "E1: $out"

# E2: an OT whose squash is empty (its tip equals its base) is refused, with the OT named
V=9.9.1
case_sandbox squash
git np "$V" >/dev/null && git push -q origin "$V/ORIGINAL" 2>/dev/null || fail "tree $V"
mk_ot e e.py 'E = 1'
git checkout -q "$V/ORIGINAL"
git branch -q -f "$V/e/RELEASE" "$V/ORIGINAL"
git push -q -f origin "$V/e/RELEASE" 2>/dev/null || true
git fetch -q origin
git checkout -q develop
rc=0
out="$(git release --version "$V" --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'nothing to bring into' <<<"$out" && grep -q 'OT e' <<<"$out" &&
	ok "E2: an OT with an empty squash is refused with a message" || fail "E2: rc=$rc $out"
