#!/usr/bin/env bash
# git publicar with branches.delivery = pr, step 1 (8.0.0 PW3): the release commit on
# '<v>/RELEASE', the annotated tag LOCAL, RELEASE pushed with a lease, the pull request opened
# and recorded (qs.publish.<v>.pr), develop untouched locally and on origin; no provider or no
# login refuses before anything changes. Fake gh (tests/hooks/fake-gh-forge) and a bare origin.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# state: every branch, tag and remote-tracking ref, the refs of origin and the publish config.
state() {
	git for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags refs/remotes
	git ls-remote origin
	git config --get-regexp '^qs\.publish\.' || true
}

case_pr_forge_setup wrapper

V=9.5.0
case_pr_release_fixture "$V"
case_serve_new_pr "$V" 12

# --- refused before changing anything: not logged in, unknown host -----------------------------
before="$(state)"
touch "$FAKE_GH/loggedout"
out="$(git publicar --version "$V" --yes 2>&1)" && fail "PW3: published without a login"
grep -q "gh is not logged in" <<<"$out" && [ "$(state)" = "$before" ] &&
	ok "PW3: not logged in is refused, nothing changed" || fail "PW3 login: $out"
rm "$FAKE_GH/loggedout"
export FORGE_URL=""
out="$(git publicar --version "$V" --yes 2>&1)" && fail "PW3: published without a provider"
grep -q "has no forge provider" <<<"$out" && [ "$(state)" = "$before" ] &&
	ok "PW3: unknown host is refused, nothing changed" || fail "PW3 provider: $out"
export FORGE_URL=git@github.com:o/r.git

# --- step 1 ------------------------------------------------------------------------------------
dev="$(git rev-parse develop)"
odev="$(git ls-remote origin refs/heads/develop | cut -f1)"
out="$(git publicar --version "$V" --yes 2>&1)" || fail "PW3: step 1 failed: $out"
rel="$(git rev-parse "refs/heads/$V/RELEASE")"
[ "$(git rev-parse develop)" = "$dev" ] && [ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$odev" ] &&
	ok "PW3: develop is unchanged, locally and on origin" || fail "PW3: develop moved"
[ "$(git rev-parse "$rel^")" = "$dev" ] && [ "$(git log -1 --format=%s "$rel")" = "chore(release): $V" ] &&
	git log -1 --format=%B "$rel" | grep "^Squashed: $V/RELEASE " >/dev/null &&
	ok "PW3: ONE release commit on RELEASE on top of develop" || fail "PW3: release commit"
[ "$(git cat-file -t "refs/tags/$V")" = tag ] && [ "$(git rev-parse "$V^{commit}")" = "$rel" ] &&
	[ -z "$(git ls-remote --tags origin "$V")" ] && ok "PW3: annotated tag on the release commit, local only" ||
	fail "PW3: tag"
[ "$(git ls-remote origin "refs/heads/$V/RELEASE" | cut -f1)" = "$rel" ] &&
	ok "PW3: RELEASE pushed to origin" || fail "PW3: RELEASE push"
[ "$(git config "qs.publish.$V.pr")" = "12 https://github.com/o/r/pull/12" ] &&
	grep -q "^POST repos/o/r/pulls" "$FAKE_GH/calls.log" &&
	ok "PW3: the pull request is opened and recorded" || fail "PW3: PR record"
grep -q "https://github.com/o/r/pull/12" <<<"$out" && grep -q "git publicar --version $V --completar" <<<"$out" &&
	ok "PW3: prints the URL and the next command" || fail "PW3: output: $out"

# --- a re-run resumes without moving anything --------------------------------------------------
before="$(state)"
git publicar --version "$V" --yes >/dev/null 2>&1 || fail "PW3: re-run failed"
[ "$(state)" = "$before" ] && ok "PW3: a re-run changes nothing" || fail "PW3: re-run moved refs"
