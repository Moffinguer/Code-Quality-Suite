#!/usr/bin/env bash
# QA of 7.2.0/flow/versions_trailer: the develop commit of a combined release carries one
# 'Versions: <tag> <RELEASE tip sha>' line per absorbed version, and the combined changelog entry
# links each absorbed tag.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
case_release_version 1.0.0 101 a.txt A
case_release_version 1.1.0 102 b.txt B
t1="$(case_tag_of 1.0.0)" t2="$(case_tag_of 1.1.0)"
[ -n "$t1" ] && [ -n "$t2" ] || fail "fixture: no release tag"
s1="$(git rev-parse "1.0.0/RELEASE")" s2="$(git rev-parse "1.1.0/RELEASE")"
git checkout -q develop
out="$(git combinar --incluir 1.0.0,1.1.0 --version 2.0.0 --yes 2>&1)" || fail "combinar: $out"
out="$(git publicar --version 2.0.0 --yes 2>&1)" || fail "publicar: $out"
msg="$(git log -1 --format=%B develop^1)" # the release, under the link of both tags
grep -qx "Versions: $t1 $s1" <<<"$msg" && grep -qx "Versions: $t2 $s2" <<<"$msg" &&
	[ "$(grep -c '^Versions: ' <<<"$msg")" = 2 ] &&
	ok "the develop commit lists both absorbed versions with their RELEASE tips" || fail "trailer: $msg"
cl="$(git show develop:CHANGELOG.md)"
grep -q "$t1" <<<"$cl" && grep -q "$t2" <<<"$cl" &&
	ok "the combined changelog entry links each absorbed tag" || fail "changelog: $(cat <<<"$cl" | head -30) / tags $t1 $t2"
