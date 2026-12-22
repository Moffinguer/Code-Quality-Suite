#!/usr/bin/env bash
# rama/publish-complete.sh - git publicar --completar (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034

# publish_complete_fail <what> <fix>: refuse with the recovery text and exit; nothing is deleted
# (RELEASE, the tag and qs.publish.<v>.* stay, so git publicar --completar can run again).
# Arguments: $1 what went wrong; $2 what to do. Returns: never (exits through die).
publish_complete_fail() {
	die "$1. Kept: $REL_RELEASE, the tag $REL_TAG and the publish state of $REL_VERSION. $2"
}

# publish_complete_cleanup: delete RELEASE locally and on origin and forget the publish state.
# Arguments: none; reads REL_VERSION REL_RELEASE. Returns: 0 (a failed origin delete only warns).
publish_complete_cleanup() {
	if [ "$(current_branch || true)" = "$REL_RELEASE" ]; then git checkout -q --detach; fi
	if exists_ref "refs/heads/$REL_RELEASE"; then git branch -q -D "$REL_RELEASE"; fi
	if git ls-remote --exit-code --heads origin "$REL_RELEASE" >/dev/null 2>&1; then
		git push -q origin --delete "$REL_RELEASE" ||
			say "WARN: $REL_RELEASE could not be deleted on origin: git push origin --delete $REL_RELEASE"
	fi
	git config --unset "qs.publish.$REL_VERSION.pr" 2>/dev/null || true
	git config --unset "qs.publish.$REL_VERSION.from" 2>/dev/null || true
	git config --unset "qs.release.$REL_VERSION.tag" 2>/dev/null || true
	fetch_origin || true
}

# qs_publish_pr_complete: land the pull request of a release (step 2 of delivery pr). Reads
# qs.publish.<v>.pr; refuses a closed PR, a PR head that is not the local RELEASE tip, and
# pending or red checks (open PR). (a) PR open and develop fast-forwards: ONE atomic push of the
# RELEASE tip to develop plus the tag. (b) PR merged by the provider (squash or merge commit): the
# merge commit tree must equal the RELEASE tree; the tag moves to the merge commit and is pushed.
# (c) merged and tagged on origin: clean up only. Then RELEASE (local and origin) and the state
# are deleted and the loose release tags are linked (publish_link_origin). Any failure keeps RELEASE, the tag and the state and prints the recovery.
# Arguments: none; reads REL_VERSION REL_RELEASE (REL_TAG is derived when empty).
# Returns: 0 when done; exits through die otherwise.
qs_publish_pr_complete() {
	local n st sha checks info msha tip otip rt rc=0
	: "${REL_TAG:=$(git config "qs.release.$REL_VERSION.tag" 2>/dev/null || render_tag "$REL_VERSION/$QS_BR_LEAF")}"
	# why: the PR layer is loaded when needed, the module may be sourced alone
	if ! declare -F qs_pr_ready >/dev/null; then
		# shellcheck source=scripts/forge/pr.sh
		. "$DIR/forge/pr.sh"
	fi
	has_origin || die "git publicar --completar needs the remote origin"
	n="$(git config "qs.publish.$REL_VERSION.pr" 2>/dev/null || true)"
	n="${n%% *}" # why: step 1 records "<number> <url>"; a bare number is accepted too
	[ -n "$n" ] || die "no pull request is recorded for $REL_VERSION (qs.publish.$REL_VERSION.pr): run git publicar --version $REL_VERSION first"
	fetch_origin || die "origin could not be fetched; nothing was changed"
	qs_pr_ready || rc=$?
	[ "$rc" = 0 ] || die "the pull request #$n cannot be read (no provider or not logged in, code $rc); nothing was changed"
	info="$(forge_pr_state "$n")" || die "the pull request #$n cannot be read; nothing was changed"
	read -r st sha msha <<<"$info"
	checks="$(forge_pr_checks "$n")" || die "the checks of #$n cannot be read; nothing was changed"
	[ "$st" != closed ] || die "the pull request #$n is closed without merging; nothing was changed. Reopen it, or open a new one: git config --unset qs.publish.$REL_VERSION.pr && git publicar --version $REL_VERSION"
	tip="$(git rev-parse -q --verify "refs/heads/$REL_RELEASE" || true)"
	otip="$(git rev-parse -q --verify "refs/remotes/origin/$REL_RELEASE" || true)"
	[ -n "$tip" ] || tip="$otip"
	[ -n "$tip" ] || publish_complete_fail "$REL_RELEASE does not exist" "Restore it: git branch $REL_RELEASE $sha"
	[ "$sha" = "$tip" ] || die "the head of #$n ($sha) is not the tip of $REL_RELEASE ($tip); nothing was changed. Push the RELEASE (git push origin $REL_RELEASE) and wait for the checks, or reset it"
	rt="$(publish_remote_tag)"
	if [ "$st" = merged ]; then
		[ -n "$msha" ] && [ "$msha" != - ] || publish_complete_fail "the merge commit of #$n is unknown" "Run git publicar --version $REL_VERSION --completar later"
		if ! git cat-file -e "$msha^{commit}" 2>/dev/null || ! git merge-base --is-ancestor "$msha" "refs/remotes/origin/$QS_BR_MAINLINE"; then
			publish_complete_fail "the merge commit $msha of #$n is not on origin/$QS_BR_MAINLINE" "Fetch and run it again"
		fi
		[ "$(git rev-parse "$msha^{tree}")" = "$(git rev-parse "$tip^{tree}")" ] ||
			publish_complete_fail "verification failed: the tree of the merge commit $msha differs from the tree of $REL_RELEASE" "Inspect git diff $msha $tip; fix $QS_BR_MAINLINE by hand, then run git publicar --version $REL_VERSION --completar again"
		if [ -n "$rt" ] && [ "$rt" != "$msha" ]; then
			publish_complete_fail "the tag $REL_TAG is on origin at another commit ($rt)" "Choose another tag or have the human move it"
		fi
		if [ "$rt" = "$msha" ]; then
			say "#$n is merged and $REL_TAG is already on origin: cleaning up"
		else
			publish_tag "$msha"
			git push -q origin "refs/tags/$REL_TAG:refs/tags/$REL_TAG" ||
				publish_complete_fail "the tag $REL_TAG could not be pushed" "Fix the push, then run git publicar --version $REL_VERSION --completar again"
			say "#$n was merged by the provider: tag $REL_TAG is now on $(git rev-parse --short "$msha") and pushed"
		fi
	else
		[ "$checks" = green ] || die "the checks of #$n are $checks; nothing was changed. Wait until they are green, then run git publicar --version $REL_VERSION --completar"
		git merge-base --is-ancestor "refs/remotes/origin/$QS_BR_MAINLINE" "$tip" ||
			publish_complete_fail "$QS_BR_MAINLINE moved: $REL_RELEASE is not a fast-forward of it" "Merge the PR in the provider and run git publicar --version $REL_VERSION --completar again, or rebase the release"
		[ -z "$rt" ] || [ "$rt" = "$tip" ] || publish_complete_fail "the tag $REL_TAG is on origin at another commit ($rt)" "Choose another tag"
		publish_tag "$tip"
		if ! git push -q --atomic origin "$tip:refs/heads/$QS_BR_MAINLINE" "refs/tags/$REL_TAG:refs/tags/$REL_TAG"; then
			publish_complete_fail "the push of $QS_BR_MAINLINE and $REL_TAG was refused (a protected branch?)" "Merge the pull request #$n in the provider (squash is fine), then run git publicar --version $REL_VERSION --completar again"
		fi
		say "pushed $QS_BR_MAINLINE and $REL_TAG in one atomic push"
	fi
	publish_complete_cleanup
	publish_link_origin
	say "published $REL_VERSION as $REL_TAG through #$n; $REL_RELEASE deleted. Update the local $QS_BR_MAINLINE: git checkout $QS_BR_MAINLINE && git pull --ff-only"
	return 0
}
