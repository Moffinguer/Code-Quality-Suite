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

# serve METHOD PATH JSON: store the fake gh's answer for METHOD PATH.
serve() { printf '%s' "$3" >"$FAKE_GH/resp/${1}_$(printf '%s' "$2" | tr '/?&=:' '_____')"; }

export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/bin"
cp "$SUITE/tests/hooks/fake-gh-forge" "$T/bin/gh"
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"

V=9.5.0
case_publish_tree "$V"
git np 100 >/dev/null && git push -q origin "$V/100/ORIGINAL" 2>/dev/null || fail "OT 100"
git nr work >/dev/null || fail "nr work"
case_commit feature.txt f "feat: add feature"
git integra --yes -m "feat(feature): add the feature" >/dev/null 2>&1 || fail "integra"
git push -q origin "$V/100/ORIGINAL" 2>/dev/null || fail "push OT ORIGINAL"
git release --yes >/dev/null 2>&1 || fail "OT release"
git release --version "$V" --yes >/dev/null 2>&1 || fail "version release"
git checkout -q develop
python3 - <<'PY'
import json
p = ".quality-rules.json"
d = json.load(open(p))
d["branches"]["delivery"] = "pr"
json.dump(d, open(p, "w"), indent=2)
PY
# the forge layer sees a GitHub origin while git itself pushes to the bare folder: a git wrapper
# answers only `git remote get-url origin` with $FORGE_URL (empty: the real answer). It lives in
# a copy of git's exec path, which git puts first in PATH for the aliases and their scripts.
real_exec="$(git --exec-path)"
mkdir -p "$T/exec"
for f in "$real_exec"/*; do ln -s "$f" "$T/exec/$(basename "$f")"; done
rm -f "$T/exec/git"
cat >"$T/exec/git" <<WRAP
#!/usr/bin/env bash
if [ "\${FORGE_URL:-}" ] && [ "\$*" = "remote get-url origin" ]; then echo "\$FORGE_URL"; exit 0; fi
exec "$real_exec/git" "\$@"
WRAP
chmod +x "$T/exec/git"
export GIT_EXEC_PATH="$T/exec"
export FORGE_URL=git@github.com:o/r.git
serve GET "repos/o/r/pulls?state=open&head=o:$V/RELEASE&base=develop" '[]'
serve POST 'repos/o/r/pulls' '{"number": 12, "html_url": "https://github.com/o/r/pull/12"}'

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
	git log -1 --format=%B "$rel" | grep -q "^Squashed: $V/RELEASE " &&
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
