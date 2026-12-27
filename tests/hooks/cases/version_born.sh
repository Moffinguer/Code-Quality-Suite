#!/usr/bin/env bash
# The CHANGELOG.md entry of a version born on another version that develop does not have yet:
# git release --version lists only its own work, also after develop moved and was brought in.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# released_ot VERSION OT FILE SUBJECT: on VERSION/ORIGINAL create the OT with one final branch
# that adds FILE, squash-integrate it with SUBJECT and run the OT release. Exits through fail on
# any error.
released_ot() {
	local v="$1" o="$2" f="$3" subject="$4"
	git checkout -q "$v/ORIGINAL" && git np "$o" >/dev/null && git push -q origin "$v/$o/ORIGINAL" 2>/dev/null &&
		git nr work >/dev/null || fail "OT $v/$o"
	case_commit "$f" "$o" "feat: work of $o"
	git integra --yes -m "$subject" >/dev/null 2>&1 || fail "integra in $v/$o"
	git push -q origin "$v/$o/ORIGINAL" 2>/dev/null || fail "push $v/$o"
	git release --yes >/dev/null 2>&1 || fail "OT release $v/$o"
}

# own_entry VERSION: print the CHANGELOG.md section of VERSION on VERSION/RELEASE.
own_entry() {
	git show "$1/RELEASE:CHANGELOG.md" | tr -d '\r' |
		awk -v v="$1" '/^## / { on = (index($0, v) > 0) } on { print }'
}

case_sandbox squash
case_commit VERSION '8.0.0' "chore: add the version file"
git np 9.0.0 >/dev/null && git push -q origin 9.0.0/ORIGINAL 2>/dev/null || fail "tree 9.0.0"
git np base >/dev/null && git push -q origin 9.0.0/base/ORIGINAL 2>/dev/null && git nr work >/dev/null || fail "OT base"
case_commit base.txt 'base' "fix: work of base"
git integra --yes -m "fix(base): repair the base" >/dev/null 2>&1 || fail "integra in base"
git push -q origin 9.0.0/base/ORIGINAL 2>/dev/null || fail "push of base"

# why: a plain source copies the work without the OT tree, which the new version does not release
git branch born-from 9.0.0/base/ORIGINAL && git nv 9.1.0 --from born-from >/dev/null 2>&1 || fail "git nv 9.1.0"
git nv 9.2.0 --from born-from >/dev/null 2>&1 || fail "git nv 9.2.0"
git branch -q -D born-from
git log -1 --format=%s 9.1.0/ORIGINAL | grep -x 'chore(version): 9.1.0' >/dev/null || fail "no version commit"
released_ot 9.1.0 own own.txt "feat(own): add the own module"
released_ot 9.2.0 other other.txt "feat(other): add the other module"

git checkout -q 9.0.0/base/ORIGINAL && git release --yes >/dev/null 2>&1 || fail "OT release of base"
git checkout -q develop && git release --version 9.0.0 --yes >/dev/null 2>&1 || fail "release 9.0.0"
grep 'Repair the base' <<<"$(own_entry 9.0.0)" >/dev/null &&
	ok "a version born from develop lists its work" || fail "9.0.0: $(own_entry 9.0.0)"

git checkout -q develop && git release --version 9.1.0 --yes >/dev/null 2>&1 || fail "release 9.1.0"
out="$(own_entry 9.1.0)"
grep 'Add the own module' <<<"$out" >/dev/null && ! grep 'Repair the base' <<<"$out" >/dev/null &&
	ok "a version born on an unpublished one leaves its work out" || fail "9.1.0: $out"

# --- develop moves and is merged into 9.2.0: neither history is listed ------------------------
git checkout -q develop && case_commit moved.txt 'moved' "fix: move develop on"
git checkout -q 9.2.0/ORIGINAL && git subir >/dev/null 2>&1 || fail "git subir of 9.2.0"
git checkout -q develop && git release --version 9.2.0 --yes >/dev/null 2>&1 || fail "release 9.2.0"
out="$(own_entry 9.2.0)"
grep 'Add the other module' <<<"$out" >/dev/null && ! grep -E 'Repair the base|Move develop on' <<<"$out" >/dev/null &&
	ok "with develop merged in, neither the source version nor develop is listed" || fail "9.2.0: $out"
