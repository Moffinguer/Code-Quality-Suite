#!/usr/bin/env bash
# The real CLI of the pull request delivery (8.0.0 PW3-PW6): git publicar --version <v> --completar
# (step 2; the number is the first field of the "<number> <url>" that step 1 stores) and
# git publicar --main [<tag>] [--completar], driven from step 1 through --completar (fast-forward)
# with the fake gh (tests/hooks/fake-gh-forge) and a bare origin. Unknown combinations are refused
# with the usage and change nothing.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# serve METHOD PATH JSON: store the fake gh's answer for METHOD PATH.
serve() { printf '%s' "$3" >"$FAKE_GH/resp/${1}_$(printf '%s' "$2" | tr '/?&=:' '_____')"; }
# snap: every ref, the refs of origin and the publish config.
snap() {
	git for-each-ref --format='%(refname) %(objectname)' refs
	git ls-remote origin
	git config --get-regexp '^qs\.publish\.' || true
}

case_pr_forge_setup wrapper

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
# FORGE_URL is the origin the forge layer sees (case_pr_forge_setup wraps git for it)
export FORGE_URL=git@github.com:o/r.git
serve GET "repos/o/r/pulls?state=open&head=o:$V/RELEASE&base=develop" '[]'
serve POST 'repos/o/r/pulls' '{"number": 12, "html_url": "https://github.com/o/r/pull/12"}'

# --- refused combinations, nothing changes -----------------------------------------------------
before="$(snap)"
for bad in "--completar" "--main --version $V" "--main --reset" "--main a b" "--main --nope" \
	"--completar --no-push --version $V" "--completar --reset --version $V"; do
	# shellcheck disable=SC2086
	out="$(git publicar $bad --yes 2>&1)" && fail "PW6: '$bad' was accepted"
	grep -q "usage: git publicar" <<<"$out" || fail "PW6: '$bad' printed no usage: $out"
done
[ "$(snap)" = "$before" ] &&
	ok "PW6: unknown combinations are refused with the usage, nothing changed" || fail "PW6: a refusal changed something"

# --- step 1, then --completar (fast-forward) ---------------------------------------------------
git publicar --version "$V" --yes >/dev/null 2>&1 || fail "PW4: step 1 failed"
rel="$(git rev-parse "refs/heads/$V/RELEASE")"
[ "$(git config "qs.publish.$V.pr")" = "12 https://github.com/o/r/pull/12" ] &&
	ok "PW4: step 1 stored '<number> <url>'" || fail "PW4: state"
serve GET 'repos/o/r/pulls/12' "{\"state\": \"open\", \"merged\": false, \"head\": {\"sha\": \"$rel\"}, \"base\": {\"ref\": \"develop\"}, \"merge_commit_sha\": null}"
serve GET 'repos/o/r/rules/branches/develop' '[]'
serve GET "repos/o/r/commits/$rel/check-runs?per_page=100" '{"check_runs": [{"name": "a", "status": "completed", "conclusion": "success"}]}'
out="$(git publicar --version "$V" --completar --yes 2>&1)" || fail "PW4: --completar failed: $out"
[ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$rel" ] && [ -n "$(git ls-remote --tags origin "$V")" ] &&
	[ -z "$(git ls-remote origin "refs/heads/$V/RELEASE")" ] && [ -z "$(git config "qs.publish.$V.pr" || true)" ] &&
	ok "PW4: --completar fast-forwards develop, pushes the tag, deletes RELEASE, clears the state" ||
	fail "PW4: completar result: $out"

# --- --main ------------------------------------------------------------------------------------
git fetch -q origin
serve GET 'repos/o/r/pulls?state=open&head=o:develop&base=main' '[]'
serve POST 'repos/o/r/pulls' '{"number": 13, "html_url": "https://github.com/o/r/pull/13"}'
out="$(git publicar --main "$V" --yes 2>&1)" || fail "PW5: --main failed: $out"
grep -q "pull/13" <<<"$out" && [ -z "$(git ls-remote origin refs/heads/main)" ] &&
	ok "PW5: --main <tag> opens develop -> main and moves nothing" || fail "PW5: main pr: $out"
out="$(git publicar --main --completar "$V" --yes 2>&1)" || fail "PW5: --main --completar failed: $out"
[ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$rel" ] &&
	ok "PW5: --main --completar fast-forwards main to the tag" || fail "PW5: main ff: $out"
