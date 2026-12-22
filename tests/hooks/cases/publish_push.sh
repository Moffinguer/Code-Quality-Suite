#!/usr/bin/env bash
# git publicar with branches.flow = squash (7.2.1/flow/publicar_push, BUG 15): develop and the
# release tag always go up in one atomic push, also when the tag is already on origin (a partial
# run pushed it alone); the command never ends well without the push.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
v=9.2.0
git checkout -q develop
git np "$v" >/dev/null && git push -q origin "$v/ORIGINAL" 2>/dev/null || fail "tree $v"
git np a >/dev/null && git push -q origin "$v/a/ORIGINAL" 2>/dev/null || fail "OT a"
git nr work >/dev/null || fail "nr work"
case_commit a.txt 'from a' "feat: work of a"
git integra --yes -m "feat(a): add module a" >/dev/null 2>&1 || fail "integra"
git push -q origin "$v/a/ORIGINAL" 2>/dev/null || fail "push OT"
git release --yes >/dev/null 2>&1 || fail "OT release"
git release --version "$v" --yes >/dev/null 2>&1 || fail "version release"
git checkout -q develop

# a rejected push of develop leaves develop, the tag and RELEASE ready locally
# shellcheck disable=SC2016
printf '#!/bin/sh\nwhile read o n r; do [ "$r" = refs/heads/develop ] && exit 1; done; exit 0\n' \
	>"$CASE_REPO.git/hooks/pre-receive"
chmod +x "$CASE_REPO.git/hooks/pre-receive"
before="$(git ls-remote origin)"
out="$(git publicar --version "$v" --yes 2>&1)" && fail "publicar passed a rejected push: $out"
rm -f "$CASE_REPO.git/hooks/pre-receive"
dev="$(git rev-parse develop)"
told="push failed: origin did not change"
again="git publicar --version $v"
grep -q "$told" <<<"$out" && grep -qF "$again" <<<"$out" && [ "$(git ls-remote origin)" = "$before" ] &&
	ok "a rejected push fails, says origin did not change and prints the command" || fail "rejected: $out"

# the connection fails: for the push alone, then for every access to origin
url="$(git remote get-url origin)"
git config remote.origin.pushurl "$CASE_REPO.gone"
out="$(git publicar --version "$v" --yes 2>&1)" && fail "publicar passed a push with no connection: $out"
git config --unset remote.origin.pushurl
grep -q "$told" <<<"$out" && grep -qF "$again" <<<"$out" && [ "$(git ls-remote origin)" = "$before" ] &&
	ok "a push that cannot connect fails the same way" || fail "push offline: $out"
git remote set-url origin "$CASE_REPO.gone"
out="$(git publicar --version "$v" --yes 2>&1)" && fail "publicar passed with origin unreachable: $out"
git remote set-url origin "$url"
grep -q "$told" <<<"$out" && grep -qF "$again" <<<"$out" && [ "$(git rev-parse develop)" = "$dev" ] &&
	ok "with origin unreachable it still says so, and keeps the one develop commit" || fail "offline: $out"

# the partial run: the tag alone reached origin (same commit); develop did not
git push -q origin "refs/tags/$v" || fail "push the tag alone"
[ "$(git ls-remote --heads origin refs/heads/develop | cut -f1)" != "$dev" ] || fail "develop already on origin"

out="$(git publicar --version "$v" --yes 2>&1)" || fail "resume with the tag on origin: $out"
[ "$(git ls-remote --heads origin refs/heads/develop | cut -f1)" = "$dev" ] &&
	[ "$(git ls-remote --tags origin "refs/tags/$v^{}" | cut -f1)" = "$dev" ] &&
	! git rev-parse -q --verify "refs/heads/$v/RELEASE" >/dev/null &&
	[ -z "$(git ls-remote --heads origin "refs/heads/$v/RELEASE")" ] &&
	ok "BUG 15: with the tag already on origin, develop and the tag end on origin; RELEASE deleted" ||
	fail "BUG 15: $out"
