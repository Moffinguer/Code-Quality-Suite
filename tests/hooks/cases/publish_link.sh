#!/usr/bin/env bash
# The link commit of git publicar (scripts/rama/publish-link.sh): the release tags that develop does
# not reach (absorbed by git combinar) become extra parents of ONE commit without file changes, on
# top of the release commit; the release tag stays on the release commit and main follows the link.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
CASE_NAME=publish_link
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# origin_at REF: the commit of REF on origin (peeled for a tag), or nothing.
origin_at() { git ls-remote origin "$1" "$1^{}" | tail -n1 | cut -f1; }
# tag_on_origin TAG COMMIT: an annotated tag on COMMIT, local and on origin.
# why: written on origin directly; the tag rules of pre-push are another case
tag_on_origin() {
	git tag -a -m "Release $1" "$1" "$2"
	git -C "$CASE_REPO.git" fetch -q "$CASE_REPO" "refs/tags/$1:refs/tags/$1" || fail "tag $1 on origin"
}

case_sandbox squash
case_set_branch delivery push
git -C "$CASE_REPO.git" update-ref refs/heads/main develop || fail "main on origin"
case_release_version 9.1.0 901 a.txt A
case_release_version 9.2.0 902 b.txt B
case_release_version 9.0.8 908 c.txt C
git checkout -q develop
c1="$(git rev-parse '9.1.0^{commit}')" c2="$(git rev-parse '9.2.0^{commit}')"
git combinar --incluir 9.1.0,9.2.0 --version 9.3.0 --yes >"$T/out" 2>&1 || fail "combinar: $(cat "$T/out")"
git checkout -q develop

# --- 9.3.0, not published yet, still holds the work of 9.1.0 and 9.2.0: nothing to link ------------
start="$(git rev-parse develop)"
git publicar --version 9.0.8 --yes >"$T/out" 2>&1 || fail "publicar 9.0.8: $(cat "$T/out")"
[ "$(git rev-parse 'develop^@')" = "$start" ] && [ "$(git rev-parse '9.0.8^{commit}')" = "$(git rev-parse develop)" ] &&
	grep -q 'not linked to develop.*: 9.1.0 9.2.0' "$T/out" && ! grep -q 'linked 9' "$T/out" &&
	ok "tags held by an open version are not linked; nothing to link gives no commit" || fail "9.0.8: $(cat "$T/out")"

# --- 9.3.0: the plan, a refused push, the resumed run ------------------------------------------
start="$(git rev-parse develop)"
git np 9.9.0 >/dev/null || fail "tree 9.9.0"
git checkout -q develop
tag_on_origin 9.0.1 "$c1~1" # an ancestor of the tag 9.1.0
printf '#!/bin/sh\nexit 1\n' >"$CASE_REPO.git/hooks/pre-receive"
chmod +x "$CASE_REPO.git/hooks/pre-receive"
git publicar --version 9.3.0 --yes >"$T/out" 2>&1 && fail "the refused push was not reported"
rel="$(git rev-parse -q --verify '9.3.0^{commit}')" || fail "9.3.0 did not land: $(cat "$T/out")"
link="$(git rev-parse develop)"
grep -q '^Plan: .*link 9.0.1, 9.1.0, 9.2.0 into develop' "$T/out" && [ "$(origin_at refs/heads/develop)" = "$start" ] &&
	ok "the plan lists the versions to link; a refused push leaves origin as it was" || fail "plan: $(cat "$T/out")"
rm "$CASE_REPO.git/hooks/pre-receive"
git publicar --version 9.3.0 --yes >"$T/out" 2>&1 || fail "publicar 9.3.0 again: $(cat "$T/out")"
[ "$(git rev-parse develop)" = "$link" ] && [ "$(origin_at refs/heads/develop)" = "$link" ] &&
	[ "$(origin_at refs/tags/9.3.0)" = "$rel" ] && ! case_on_origin 9.3.0/RELEASE &&
	ok "the resumed run pushes the same link, with the tag on the release commit" || fail "resume: $(cat "$T/out")"
[ "$(git rev-parse "$link^1")" = "$rel" ] && [ "$(git rev-parse "$rel^@")" = "$start" ] &&
	[ "$(git rev-parse "$link^{tree}")" = "$(git rev-parse "$rel^{tree}")" ] && [ -z "$(git status --porcelain)" ] &&
	ok "one link commit on top of the release commit, same tree" || fail "shape: $(git log --format='%h %p %s' -3 develop)"
[ "$(git rev-parse "$link^@" | sed 1d | sort)" = "$(printf '%s\n' "$c1" "$c2" | sort)" ] &&
	git merge-base --is-ancestor 9.0.1 develop && git log -1 --format=%B "$link" | grep '9.0.1, 9.1.0, 9.2.0' >/dev/null &&
	ok "parents: the loose tags without the ancestor of another; the message lists all" || fail "parents: $(git log -1 --format='%P %B' "$link")"

# --- the CI checks take it --------------------------------------------------------------------
# check NAME AFTER: the output of one flow check on the push start..AFTER of develop.
check() { bash "$SUITE/scripts/ci-flow-check.sh" "$1" --ref refs/heads/develop --before "$start" --after "$2" 2>&1; }
for chk in names messages history specials develop; do
	out="$(check "$chk" "$link")" || fail "check $chk: $out"
done
# why: the sandbox has no section per combined version, which the trace part reports for the release
[ "$(check tags "$link")" = "$(check tags "$rel")" ] || fail "check tags: $(check tags "$link")"
ok "the flow checks report nothing about the link"
out="$(. "$SUITE/scripts/flow-check-lib.sh" && fc_commits "$start" "$link")"
[ "$out" = "$rel"$'\n'"$link" ] && ok "a range over develop lists the release and the link only" || fail "range: $out"

# --- main follows the link; the next version starts at the tip of develop ---------------
git publicar --main >"$T/out" 2>&1 || fail "--main: $(cat "$T/out")"
[ "$(origin_at refs/heads/main)" = "$link" ] && ok "--main moves main to the link, on top of the release commit" || fail "main: $(cat "$T/out")"
out="$(git arbol 2>&1)"
grep -q '9.9.0/ORIGINAL.* 2 behind develop' <<<"$out" && ok "git arbol counts the release and the link, not the linked commits" || fail "arbol: $out"
git np 9.10.0 >/dev/null || fail "np 9.10.0"
[ "$(git merge-base 9.10.0/ORIGINAL develop)" = "$link" ] && ok "a new version starts at the link" || fail "np base"
out="$(git changelog 9.10.0 2>&1 || true)"
! grep -qE 'add (a|b)\.txt|901|902' <<<"$out" && ok "git changelog does not list linked work" || fail "changelog: $out"
