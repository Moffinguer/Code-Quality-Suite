#!/usr/bin/env bash
# git bug-conocido under branches.delivery (8.0.0 bug_pr; spec G1, HC4): the develop row goes
# through a pull request when the delivery is pr, ORIGINALs and finals keep the direct push, and
# without a login the develop part is refused while the other branches are still done. The
# provider is the FAKE gh (tests/hooks/fake-gh-forge); the real origin is a local bare folder.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

export FAKE_GH="$T/gh"
mkdir -p "$FAKE_GH/resp" "$T/fakebin"
cp "$SUITE/tests/hooks/fake-gh-forge" "$T/fakebin/gh"
chmod +x "$T/fakebin/gh"
export PATH="$T/fakebin:$PATH" QS_PUBLISH=0 GIT_SSH_COMMAND=false
serve_pr='{"number": 12, "html_url": "https://github.com/o/r/pull/12"}'
printf '%s' "$serve_pr" >"$FAKE_GH/resp/POST_repos_o_r_pulls"

V=9.8.0 OT="$V/500"

# sync: refresh the remote-tracking refs from the bare folder (origin points at the fake GitHub URL).
sync() { git fetch -q "$CASE_REPO.git" "+refs/heads/*:refs/remotes/origin/*"; }

# bug_sandbox DELIVERY: the sandbox of known_bug.sh, a GitHub-looking origin that pushes to the
# bare folder, and branches.delivery set in the sandbox rules file.
bug_sandbox() {
	local bare
	case_sandbox squash
	bare="$CASE_REPO.git"
	python3 - "$1" <<'PY'
import json, sys
p = ".quality-rules.json"
d = json.load(open(p))
d.setdefault("branches", {})["delivery"] = sys.argv[1]
json.dump(d, open(p, "w"), indent=2)
PY
	printf '# Known bugs\n\n| Date | Where | Symptom | Status |\n| --- | --- | --- | --- |\n' >KNOWN_BUGS.md
	git add KNOWN_BUGS.md && git commit -q -m "docs: known bugs" && case_push_merge_flow origin develop || fail "seed develop"
	git np "$V" >/dev/null && git np 500 >/dev/null || fail "tree $OT"
	git nr a >/dev/null && case_commit a.py 'A = 1' "feat: add a" && git push -q origin "$OT/a" || fail "final a"
	sync
	# why: the provider is found from the fetch URL; pushes still go to the bare folder
	git remote set-url origin git@github.com:o/r.git
	git config "url.$bare.pushInsteadOf" git@github.com:o/r.git
	rm -f "$FAKE_GH/loggedout" "$FAKE_GH/calls.log"
}

# --- delivery push: unchanged (known_bug.sh covers the whole flow) ---------------------------
bug_sandbox push
before="$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)"
out="$(git bug-conocido "push mode" "direct" 2>&1)" || fail "push mode: $out"
[ "$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)" != "$before" ] && [ ! -e "$FAKE_GH/calls.log" ] &&
	ok "delivery push: develop gets the row directly, no gh call" || fail "push mode: $out"

# --- delivery pr: develop untouched, PR from a valid branch ----------------------------------
bug_sandbox pr
before="$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)"
out="$(git bug-conocido "pr mode" "via PR" 2>&1)" || fail "pr mode: $out"
after="$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)"
br="$(git ls-remote "$CASE_REPO.git" "refs/heads/$V/bug/*" | sed 's|.*refs/heads/||')"
[ "$after" = "$before" ] && ok "delivery pr: develop is untouched on origin" || fail "develop moved: $out"
[ "$(wc -l <<<"$br")" = 1 ] && . "$SUITE/scripts/git-flow-lib.sh" && valid_branch_name "$br" >/dev/null &&
	ok "delivery pr: the row sits on a valid branch ($br)" || fail "branch name: '$br' $out"
grep -q "^POST repos/o/r/pulls" "$FAKE_GH/calls.log" && grep -q "^  head=$br$" "$FAKE_GH/calls.log" &&
	grep -q '^  base=develop$' "$FAKE_GH/calls.log" && grep -q 'pull/12' <<<"$out" &&
	ok "delivery pr: PR opened to develop and its URL printed" || fail "PR: $out"
sync
for b in "$V/ORIGINAL" "$OT/ORIGINAL"; do
	git show "origin/$b:KNOWN_BUGS.md" | grep 'pr mode' >/dev/null || fail "$b did not get the row: $out"
done
ok "delivery pr: ORIGINALs keep the direct push"

# --- delivery pr without a login: develop refused, the rest done ------------------------------
bug_sandbox pr
touch "$FAKE_GH/loggedout"
before="$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)"
out="$(git bug-conocido "no login" "refused" 2>&1)" || fail "no login: $out"
sync
[ "$(git ls-remote "$CASE_REPO.git" refs/heads/develop | cut -f1)" = "$before" ] && grep -q 'develop: refused' <<<"$out" &&
	[ -z "$(git ls-remote "$CASE_REPO.git" "refs/heads/$V/bug/*")" ] &&
	ok "delivery pr, no login: develop refused, nothing pushed for it" || fail "no login develop: $out"
git show "origin/$V/ORIGINAL:KNOWN_BUGS.md" | grep 'no login' >/dev/null &&
	git show "origin/$OT/ORIGINAL:KNOWN_BUGS.md" | grep 'no login' >/dev/null &&
	ok "delivery pr, no login: the other branches are done" || fail "no login others: $out"
rm -f "$FAKE_GH/loggedout"
