#!/usr/bin/env bash
# End to end of the pull request delivery (8.0.0 PW3-PW7): a version tree, git release, then
# git publicar --version (PR open, develop untouched) -> merge by the fake gh -> --version
# --completar (develop and tag on origin, RELEASE gone) -> --main (PR develop -> main) -> merge ->
# --main --completar (main fast-forwarded to the tag), with a bare origin, the fake gh
# (tests/hooks/fake-gh-forge) and the installed pre-push flow checks (G1, G2, tags) judging every
# push. The fixtures are those of publish_pr_cli.sh.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# serve METHOD PATH JSON: store the fake gh's answer for METHOD PATH.
serve() { printf '%s' "$3" >"$FAKE_GH/resp/${1}_$(printf '%s' "$2" | tr '/?&=:' '_____')"; }
# o_ref REF: the commit REF points to on origin (empty when absent).
o_ref() { git ls-remote origin "$1" | cut -f1; }

export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/bin"
cp "$SUITE/tests/hooks/fake-gh-forge" "$T/bin/gh"
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"

V=9.6.0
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
# the forge layer sees a GitHub origin while git pushes to the bare folder (see publish_pr_cli.sh)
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
dev0="$(o_ref refs/heads/develop)"

# --- 1. step 1: the PR is open, develop and main are untouched ---------------------------------
serve GET "repos/o/r/pulls?state=open&head=o:$V/RELEASE&base=develop" '[]'
serve POST 'repos/o/r/pulls' '{"number": 21, "html_url": "https://github.com/o/r/pull/21"}'
out="$(git publicar --version "$V" --yes 2>&1)" || fail "step 1 failed (a flow check refused?): $out"
rel="$(git rev-parse "refs/heads/$V/RELEASE")"
[ "$(o_ref "refs/heads/$V/RELEASE")" = "$rel" ] && [ "$(o_ref refs/heads/develop)" = "$dev0" ] &&
	[ -z "$(o_ref refs/heads/main)" ] && [ -z "$(git ls-remote --tags origin "$V")" ] &&
	[ "$(git config "qs.publish.$V.pr")" = "21 https://github.com/o/r/pull/21" ] &&
	ok "e2e: step 1 pushed RELEASE and opened PR 21, develop and tags on origin untouched" || fail "e2e: step 1 state: $out"
git rev-parse -q --verify "refs/tags/$V" >/dev/null && ok "e2e: step 1 made the local annotated tag" || fail "e2e: local tag"

# --- 2. the fake forge marks the PR green; --completar fast-forwards develop and tags ----------
serve GET 'repos/o/r/pulls/21' "{\"state\": \"open\", \"merged\": false, \"head\": {\"sha\": \"$rel\"}, \"base\": {\"ref\": \"develop\"}, \"merge_commit_sha\": null}"
serve GET 'repos/o/r/rules/branches/develop' '[]'
serve GET "repos/o/r/commits/$rel/check-runs?per_page=100" '{"check_runs": [{"name": "ci", "status": "completed", "conclusion": "success"}]}'
out="$(git publicar --version "$V" --completar --yes 2>&1)" || fail "--completar failed (a flow check refused?): $out"
[ "$(o_ref refs/heads/develop)" = "$rel" ] && [ "$(o_ref "refs/tags/$V^{}")" = "$rel" ] &&
	[ -z "$(o_ref "refs/heads/$V/RELEASE")" ] && [ -z "$(git config "qs.publish.$V.pr" || true)" ] &&
	ok "e2e: --completar put develop and the tag on the release commit, RELEASE gone, state cleared" || fail "e2e: completar state: $out"
[ -z "$(o_ref refs/heads/main)" ] && ok "e2e: main still untouched" || fail "e2e: main moved early"

# --- 3. --main opens develop -> main and moves nothing -----------------------------------------
git fetch -q origin
# why: --completar updates only origin; G2 reads the local develop first, so a human catches up
git merge -q --ff-only origin/develop || fail "local develop does not fast-forward to origin"
serve GET 'repos/o/r/pulls?state=open&head=o:develop&base=main' '[]'
serve POST 'repos/o/r/pulls' '{"number": 22, "html_url": "https://github.com/o/r/pull/22"}'
out="$(git publicar --main "$V" --yes 2>&1)" || fail "--main failed: $out"
grep -q "pull/22" <<<"$out" && [ -z "$(o_ref refs/heads/main)" ] && [ "$(o_ref refs/heads/develop)" = "$rel" ] &&
	ok "e2e: --main opened PR 22 develop -> main, nothing moved" || fail "e2e: main PR: $out"

# --- 4. fake merge; --main --completar fast-forwards main to the tag --------------------------
serve GET 'repos/o/r/pulls/22' "{\"state\": \"closed\", \"merged\": true, \"head\": {\"sha\": \"$rel\"}, \"base\": {\"ref\": \"main\"}, \"merge_commit_sha\": \"$rel\"}"
out="$(git publicar --main --completar "$V" --yes 2>&1)" || fail "--main --completar failed (G2 or tags refused?): $out"
[ "$(o_ref refs/heads/main)" = "$rel" ] && [ "$(o_ref refs/heads/develop)" = "$rel" ] && [ "$(o_ref "refs/tags/$V^{}")" = "$rel" ] &&
	ok "e2e: --main --completar fast-forwarded main to the tag" || fail "e2e: main ff: $out"
