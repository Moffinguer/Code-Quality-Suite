#!/usr/bin/env bash
# git publicar --completar (delivery pr, step 2; spec PW4): qs_publish_pr_complete against a bare
# origin and the FAKE gh (tests/hooks/fake-gh-forge). Cases: (a) PR open and green, ff push of the
# RELEASE tip and the tag; (b) the push is refused, the provider squashes, the tree is verified,
# the tag moves to the merge commit and is pushed; (c) merged and tagged: clean up only. Refusals:
# no PR recorded, closed, head mismatch, pending, red; a verification failure keeps RELEASE, the
# tag and the state.
# The step-1 state is written by hand (git config qs.publish.<v>.pr), step 1 is another task.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_pr_forge_setup

# the rama functions without the command dispatch at the end of git-rama.sh
sed -e "s|^DIR=.*|DIR=\"$SUITE/scripts\"|" -e '/^case "\$CMD" in/,$d' "$SUITE/scripts/git-rama.sh" >"$T/rama-lib.sh"

# serve PATH JSON: store the fake gh answer for GET PATH.
serve() {
	printf '%s' "$2" >"$FAKE_GH/resp/GET_$(printf '%s' "$1" | tr '/?&=:' '_____')"
}
# pr_serve STATE MERGED HEAD MERGE_SHA CONCLUSION: the pull request 7 and its check run.
pr_serve() {
	serve 'repos/o/r/pulls/7' "{\"state\": \"$1\", \"merged\": $2, \"head\": {\"sha\": \"$3\"}, \"base\": {\"ref\": \"develop\"}, \"merge_commit_sha\": $4}"
	serve 'repos/o/r/rules/branches/develop' '[]'
	if [ "$5" = pending ]; then
		serve "repos/o/r/commits/$3/check-runs?per_page=100" '{"check_runs": [{"name": "a", "status": "in_progress", "conclusion": null}]}'
	else
		serve "repos/o/r/commits/$3/check-runs?per_page=100" "{\"check_runs\": [{\"name\": \"a\", \"status\": \"completed\", \"conclusion\": \"$5\"}]}"
	fi
}
# complete: run qs_publish_pr_complete for 1.0.0 (the tag 1.0.0); prints its output; returns its status.
complete() {
	# why: origin is a bare folder; the forge layer must see the GitHub URL of o/r instead
	bash -c ". '$T/rama-lib.sh'; . '$SUITE/scripts/forge/pr.sh'; forge_url() { echo git@github.com:o/r.git; }; REL_VERSION=1.0.0 REL_RELEASE=1.0.0/RELEASE REL_TAG=1.0.0; qs_publish_pr_complete" 2>&1
}
# setup: a squash sandbox with 1.0.0/RELEASE (one commit on develop) pushed, the local annotated
# tag 1.0.0 on its tip, the PR 7 recorded; origin appears as the GitHub repository o/r.
# Sets TIP (the RELEASE tip) and DEV (the develop tip).
setup() {
	local tree
	case_sandbox squash
	git checkout -q -b 1.0.0/RELEASE develop
	printf 'release\n' >release.txt
	printf '1.0.0\n' >VERSION
	printf '# Changelog\n\n## 1.0.0 - 2026-01-01\n\n- feat: release\n' >CHANGELOG.md
	printf '# sandbox\n\n<!-- qs:version -->version 1.0.0<!-- /qs:version -->\n' >README.md
	git add release.txt VERSION CHANGELOG.md README.md
	tree="$(git write-tree)"
	DEV="$(git rev-parse develop)"
	TIP="$(case_tree_commit "$DEV" "$tree" "chore(release): 1.0.0")"
	# why: the release commit carries the real trailers (Refs, Squashed) as publish_message writes them
	bash -c ". '$T/rama-lib.sh'; REL_VERSION=1.0.0 REL_RELEASE=1.0.0/RELEASE REL_TAG=1.0.0; publish_message '$DEV' '$TIP'" >"$T/relmsg" 2>/dev/null || fail "publish_message"
	TIP="$(git commit-tree "$tree" -p "$DEV" -F "$T/relmsg")"
	git reset -q --hard "$TIP"
	git push -q origin 1.0.0/RELEASE || fail "push RELEASE"
	git tag -a -m "Release 1.0.0" 1.0.0 "$TIP"
	git config qs.publish.1.0.0.pr 7
	pr_serve open false "$TIP" null success
	git checkout -q --detach
}
# kept: the RELEASE (local and origin), the tag and the state are all still there.
kept() {
	git rev-parse -q --verify refs/heads/1.0.0/RELEASE >/dev/null &&
		git ls-remote --exit-code --heads origin 1.0.0/RELEASE >/dev/null &&
		git rev-parse -q --verify refs/tags/1.0.0 >/dev/null &&
		[ "$(git config qs.publish.1.0.0.pr)" = 7 ]
}
# origin_state: every ref of origin.
origin_state() { git ls-remote origin; }
# refused WORD OUT: the run failed (status in $?) is checked by the caller; here OUT has WORD,
# origin and the local refs did not move and the state is kept.
refusal() {
	local word="$1" label="$2" before out rc=0
	before="$(
		origin_state
		case_state refs/heads refs/tags
	)"
	out="$(complete)" || rc=$?
	[ "$rc" != 0 ] && grep -qF -- "$word" <<<"$out" &&
		[ "$before" = "$(
			origin_state
			case_state refs/heads refs/tags
		)" ] && kept &&
		ok "publish_pr_complete: $label refused, nothing changed" || fail "publish_pr_complete: $label: rc=$rc $out"
}

# --- (a) open, green: atomic ff push of the tip and the tag -----------------------------------
setup
out="$(complete)" || fail "case a: $out"
[ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$TIP" ] &&
	[ "$(git ls-remote origin 'refs/tags/1.0.0^{}' | cut -f1)" = "$TIP" ] &&
	ok "publish_pr_complete: (a) develop and the tag on origin are the RELEASE tip" || fail "publish_pr_complete: (a) refs: $out"
[ -z "$(git ls-remote origin refs/heads/1.0.0/RELEASE)" ] && ! git rev-parse -q --verify refs/heads/1.0.0/RELEASE >/dev/null &&
	[ -z "$(git config --get qs.publish.1.0.0.pr || true)" ] &&
	ok "publish_pr_complete: (a) RELEASE deleted locally and on origin, state forgotten" || fail "publish_pr_complete: (a) cleanup"

# --- refusals ---------------------------------------------------------------------------------
setup
git config --unset qs.publish.1.0.0.pr
out="$(complete)" && fail "no PR recorded was accepted"
grep -qF "no pull request is recorded" <<<"$out" && ok "publish_pr_complete: no recorded PR refused" || fail "publish_pr_complete: no PR: $out"
git config qs.publish.1.0.0.pr 7
pr_serve closed false "$TIP" null success
refusal "is closed" "a closed PR"
pr_serve open false "0000000000000000000000000000000000000000" null success
refusal "is not the tip" "a head mismatch"
pr_serve open false "$TIP" null pending
refusal "pending" "pending checks"
pr_serve open false "$TIP" null failure
refusal "red" "red checks"

# --- (b) push refused, provider squash, verification, tag moved ------------------------------------
setup
cat >"$CASE_REPO.git/hooks/pre-receive" <<'HOOK'
#!/bin/sh
while read -r o n r; do [ "$r" = refs/heads/develop ] && { echo "GH013 protected" >&2; exit 1; }; done
exit 0
HOOK
chmod +x "$CASE_REPO.git/hooks/pre-receive"
out="$(complete)" && fail "a refused push was accepted"
grep -qF "was refused" <<<"$out" && kept && [ -z "$(git ls-remote origin refs/tags/1.0.0)" ] &&
	ok "publish_pr_complete: (b) a refused push keeps RELEASE, the tag and the state, tells the recovery" || fail "publish_pr_complete: (b) refused: $out"
rm "$CASE_REPO.git/hooks/pre-receive"
SQ="$(GIT_DIR="$CASE_REPO.git" case_tree_commit "$DEV" "$(git rev-parse "$TIP^{tree}")" "chore(release): 1.0.0 squash")"
git -C "$CASE_REPO.git" update-ref refs/heads/develop "$SQ"
pr_serve closed true "$TIP" "\"$SQ\"" success
out="$(complete)" || fail "case b: $out"
[ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$SQ" ] &&
	[ "$(git ls-remote origin 'refs/tags/1.0.0^{}' | cut -f1)" = "$SQ" ] &&
	[ "$(git rev-parse '1.0.0^{commit}')" = "$SQ" ] &&
	ok "publish_pr_complete: (b) the tag moved to the merge commit and was pushed" || fail "publish_pr_complete: (b) tag: $out"
[ -z "$(git ls-remote origin refs/heads/1.0.0/RELEASE)" ] && ! git rev-parse -q --verify refs/heads/1.0.0/RELEASE >/dev/null &&
	[ -z "$(git config --get qs.publish.1.0.0.pr || true)" ] &&
	ok "publish_pr_complete: (b) RELEASE deleted, state forgotten" || fail "publish_pr_complete: (b) cleanup"

# --- verification failure keeps everything ----------------------------------------------------
setup
printf 'other\n' >other.txt
git add other.txt
BAD="$(case_tree_commit "$DEV" "$(git write-tree)" "chore: other tree")"
git -C "$CASE_REPO.git" fetch -q "$CASE_REPO" "$BAD"
git -C "$CASE_REPO.git" update-ref refs/heads/develop "$BAD"
pr_serve closed true "$TIP" "\"$BAD\"" success
refusal "verification failed" "a merge commit with another tree"
[ -z "$(git ls-remote origin refs/tags/1.0.0)" ] && [ "$(git rev-parse '1.0.0^{commit}')" = "$TIP" ] &&
	ok "publish_pr_complete: a verification failure leaves the tag where it was" || fail "publish_pr_complete: tag moved"

# --- (c) merged and tagged: clean up only -----------------------------------------------------
setup
git -C "$CASE_REPO.git" update-ref refs/heads/develop "$TIP"
git push -q origin refs/tags/1.0.0 2>/dev/null || fail "push the tag"
pr_serve closed true "$TIP" "\"$TIP\"" success
out="$(complete)" || fail "case c: $out"
[ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$TIP" ] &&
	[ -z "$(git ls-remote origin refs/heads/1.0.0/RELEASE)" ] && ! git rev-parse -q --verify refs/heads/1.0.0/RELEASE >/dev/null &&
	[ -z "$(git config --get qs.publish.1.0.0.pr || true)" ] && git rev-parse -q --verify refs/tags/1.0.0 >/dev/null &&
	ok "publish_pr_complete: (c) merged and tagged: only cleanup" || fail "publish_pr_complete: (c): $out"

# --- a loose release tag is linked on top of the landed release, with a push of its own -----------
setup
side="$(git commit-tree "$DEV^{tree}" -p "$DEV" -m "chore: side")"
git tag -a -m "Release 0.9.0" 0.9.0 "$side"
git -C "$CASE_REPO.git" fetch -q "$CASE_REPO" refs/tags/0.9.0:refs/tags/0.9.0
out="$(complete)" || fail "case link: $out"
[ "$(git rev-parse 'origin/develop^@')" = "$TIP"$'\n'"$side" ] && [ "$(git ls-remote origin refs/heads/develop | cut -f1)" = "$(git rev-parse origin/develop)" ] &&
	[ "$(git rev-parse 'origin/develop^{tree}')" = "$(git rev-parse "$TIP^{tree}")" ] && [ "$(git rev-parse '1.0.0^{commit}')" = "$TIP" ] &&
	ok "publish_pr_complete: loose tag linked on top of the release" || fail "publish_pr_complete: link: $out"
