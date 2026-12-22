#!/usr/bin/env bash
# The nightly line (7.2.0/flow/nightly_line): the protected base nightly/ORIGINAL, parallel to develop, whose OT trees
# 'nightly/<ot>/...' carry no version, work like version trees (np, nr, es, integra, subir), and
# move into a version with git promover; release and publicar refuse on it.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
V=9.0.0
git np "$V" >/dev/null && git checkout -q develop || fail "nightly: version tree $V"
git branch nightly/ORIGINAL develop && git push -q origin nightly/ORIGINAL 2>/dev/null && git checkout -q nightly/ORIGINAL || fail "nightly: create the line"

# an OT tree under nightly, built by np / nr
git np exp1 >/dev/null || fail "nightly: np exp1"
[ "$(git branch --show-current)" = "nightly/exp1/ORIGINAL" ] &&
	ok "nightly: np from nightly makes nightly/<ot>/ORIGINAL" || fail "nightly: np"
git nr feat >/dev/null || fail "nightly: nr feat"
case_commit a.py 'A = 1' "feat: add a"
git push -q origin nightly/exp1/feat 2>/dev/null || fail "nightly: push child"
git integra --yes -m "feat(exp1): add a" >/dev/null 2>&1 || fail "nightly: integra child"
[ "$(git branch --show-current)" = "nightly/exp1/ORIGINAL" ] && [ "$(git rev-list --parents -n1 HEAD | wc -w)" = 2 ] &&
	ok "nightly: a final integrates into its ORIGINAL as one commit" || fail "nightly: integra"
git subir >/dev/null 2>&1 && case_on_origin nightly/exp1/ORIGINAL &&
	ok "nightly: git subir pushes the OT ORIGINAL" || fail "nightly: subir"

# a child that is not integrated: it must follow its OT to the version
git checkout -q nightly/exp1/ORIGINAL && git nr keep >/dev/null && case_commit k.py 'K = 1' "feat: add k"
git push -q origin nightly/exp1/keep 2>/dev/null || fail "nightly: push keep"
git checkout -q nightly/exp1/ORIGINAL

# es builds a second tree under the nightly root
printf 'nightly\n  exp2\n    one\n    two\n' | git es >/dev/null 2>&1 &&
	case_local_has nightly/exp2/one && case_local_has nightly/exp2/two &&
	ok "nightly: git es creates the OT tree under the nightly root" || fail "nightly: es"

# refusals
git checkout -q nightly/exp1/ORIGINAL
out="$(git integra --yes -m "feat: x" 2>&1)" && fail "nightly: an OT ORIGINAL integrated into nightly"
grep -q promover <<<"$out" && ok "nightly: OT ORIGINAL integra refused with the promover hint" || fail "nightly: integra hint: $out"
out="$(git release 2>&1)" && fail "nightly: release ran on nightly"
grep -q promover <<<"$out" && ok "nightly: release refused, hint to promote first" || fail "nightly: release: $out"
out="$(git publicar --version nightly 2>&1)" && fail "nightly: publicar ran on nightly"
grep -q promover <<<"$out" && ok "nightly: publicar refused, hint to promote first" || fail "nightly: publicar: $out"
git checkout -q develop
before="$(git for-each-ref refs | sha1sum)"
out="$(git promover exp1 --version 9.9.9 2>&1)" && fail "nightly: promote into a missing version"
[ "$(git for-each-ref refs | sha1sum)" = "$before" ] && ok "nightly: missing version refused, nothing changed" || fail "nightly: $out"
git checkout -q nightly/exp2/one
out="$(git promover exp2 --version $V 2>&1)" && fail "nightly: promoted with a branch checked out"
ok "nightly: a checked out branch refuses the move"
git checkout -q develop

# promote
out="$(git promover exp1 --version $V -n 2>&1)" && case_local_has nightly/exp1/ORIGINAL && ! case_local_has "$V/exp1/ORIGINAL" &&
	ok "nightly: -n only shows the plan" || fail "nightly: dry run: $out"
git promover exp1 --version $V >/dev/null 2>&1 || fail "nightly: promote exp1"
case_local_has "$V/exp1/ORIGINAL" && ! case_local_has nightly/exp1/ORIGINAL && case_on_origin "$V/exp1/ORIGINAL" &&
	! case_on_origin nightly/exp1/ORIGINAL &&
	ok "nightly: OT moved to the version, old names gone locally and on origin" || fail "nightly: promote result"
git merge-base --is-ancestor "$V/ORIGINAL" "$V/exp1/ORIGINAL" && git show "$V/exp1/ORIGINAL:a.py" >/dev/null &&
	[ "$(git rev-list --count "$V/ORIGINAL..$V/exp1/ORIGINAL")" = 1 ] &&
	git merge-base --is-ancestor "$V/exp1/ORIGINAL" "$V/exp1/keep" && git show "$V/exp1/keep:k.py" >/dev/null &&
	ok "nightly: the OT sits on top of the version ORIGINAL with its work" || fail "nightly: promote base"
git promover exp1 --version $V >/dev/null 2>&1 && fail "nightly: promoted a tree that no longer exists"
ok "nightly: a second promote of the same OT is refused"
# target taken
git branch -q nightly/exp1/ORIGINAL nightly/ORIGINAL
out="$(git promover exp1 --version $V 2>&1)" && fail "nightly: promoted over an existing target"
grep -q 'already exists' <<<"$out" && ok "nightly: an existing target is refused" || fail "nightly: target: $out"
