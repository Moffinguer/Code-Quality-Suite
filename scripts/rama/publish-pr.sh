#!/usr/bin/env bash
# rama/publish-pr.sh - git publicar step 1 with branches.delivery = pr (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034
# why: the provider-agnostic pull request API (qs_pr_open and its return codes)
# shellcheck disable=SC1091
. "$DIR/forge/pr.sh"

# publish_pr_build <base> <tip>: make the release commit on REL_RELEASE: ONE single-parent commit
# on top of <base> (a develop commit that <tip> contains) with the tree of <tip> and the message
# of publish_message; the hooks run. develop is not touched. On any failure REL_RELEASE goes back
# to <tip>.
# Arguments: $1 the develop commit; $2 the RELEASE tip. Returns: 0 when committed (REL_RELEASE is
# checked out at the new commit), 1 otherwise.
publish_pr_build() {
	local base="$1" tip="$2" msg
	msg="$(git rev-parse --absolute-git-dir)/quality-suite/PUBLISH_MSG"
	mkdir -p "$(dirname "$msg")"
	publish_message "$base" "$tip" >"$msg"
	git checkout -q "$REL_RELEASE" || return 1
	if git reset -q --soft "$base" &&
		git commit -q --cleanup=whitespace -F "$msg" &&
		[ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$tip^{tree}")" ]; then
		return 0
	fi
	git reset -q --hard "$tip"
	return 1
}

# publish_pr_built <base>: whether REL_RELEASE already is the release commit on top of <base>
# (a re-run after the commit was made): one commit above <base>, subject of the release, tag on it.
# Arguments: $1 the develop commit. Returns: 0 when built, 1 otherwise.
publish_pr_built() {
	local tip
	tip="$(git rev-parse "refs/heads/$REL_RELEASE")"
	[ "$(git rev-parse -q --verify "$tip^" || true)" = "$1" ] || return 1
	[ "$(git log -1 --format=%s "$tip")" = "$(release_subject "$REL_TAG")" ] || return 1
	git log -1 --format=%B "$tip" | grep '^Squashed: ' >/dev/null || return 1
	exists_ref "refs/tags/$REL_TAG" && [ "$(git rev-parse "refs/tags/$REL_TAG^{commit}")" = "$tip" ]
}

# publish_pr_push: push REL_RELEASE to origin with a lease on the tip fetched just before (a new
# branch on origin needs none). The tag and develop are NOT pushed.
# Arguments: none. Returns: 0 when pushed; 1 when rejected (origin unchanged).
publish_pr_push() {
	local o lease=() log
	log="$(git rev-parse --absolute-git-dir)/quality-suite/publish-push.log"
	mkdir -p "$(dirname "$log")"
	o="$(git rev-parse -q --verify "refs/remotes/origin/$REL_RELEASE" || true)"
	[ -z "$o" ] || lease=("--force-with-lease=refs/heads/$REL_RELEASE:$o")
	git push -q origin ${lease[@]+"${lease[@]}"} "refs/heads/$REL_RELEASE:refs/heads/$REL_RELEASE" >"$log" 2>&1 || {
		cat "$log" >&2
		return 1
	}
}

# qs_publish_pr_open: publish a release through a pull request (step 1): the rebased RELEASE
# becomes ONE release commit on top of develop, the annotated tag stays LOCAL, RELEASE is pushed
# with a lease, the pull request RELEASE -> develop is opened and recorded in git config
# qs.publish.<v>.pr as "<number> <url>"; develop (local and origin) does not move. Without a
# provider or a login it refuses before changing anything. Re-running resumes (build, push, PR).
# Arguments: none; reads the REL_* variables of release_args. Returns: 0; exits through die on a
# refusal, a stop or a failure.
qs_publish_pr_open() {
	local start base tip old rebased=0 entry rc=0 out num url body
	cd "$(git rev-parse --show-toplevel)" || die "cannot enter the top of the work tree"
	has_origin || die "branches.delivery is pr but there is no origin remote; nothing was changed"
	[ "$REL_PUSH" = 1 ] || die "--no-push cannot open a pull request; nothing was changed"
	qs_pr_ready || rc=$?
	case "$rc" in
	0) ;;
	3) die "branches.delivery is pr but the origin host has no forge provider: set branches.delivery to push; nothing was changed" ;;
	*) die "branches.delivery is pr but gh is missing or not logged in: gh auth login, or set branches.delivery to push; nothing was changed" ;;
	esac
	publish_forget_stale
	if rebase_in_progress; then
		[ "$(rebase_state head-name)" = "refs/heads/$REL_RELEASE" ] ||
			die "a rebase is stopped: finish it (git rebase --continue) or give it up (git rebase --abort), then run git publicar again"
		say "resuming the rebase of $REL_RELEASE onto $QS_BR_MAINLINE..."
		publish_rebase "$(rebase_state onto)"
	fi
	require_clean || die "working tree not clean: commit or stash first"
	fetch_origin
	exists_branch "$REL_RELEASE" || die "'$REL_RELEASE' does not exist: prepare it first with git release --version $REL_VERSION"
	! checked_out_elsewhere "$REL_RELEASE" || die "'$REL_RELEASE' is checked out in another worktree: free it there first (git switch -)"
	start="$(current_branch || true)"
	publish_local_release
	tip="$PUB_TIP"
	[ "$(branch_tip "$QS_BR_MAINLINE")" = diverged ] && die "$QS_BR_MAINLINE: local and origin diverged; pull it first"
	base="$(best_ref "$QS_BR_MAINLINE" || true)"
	[ -n "$base" ] || die "'$QS_BR_MAINLINE' does not exist"
	base="$(git rev-parse "$base^{commit}")"
	[ -z "$(publish_remote_tag)" ] || die "tag '$REL_TAG' is already on origin; give another: git publicar <tag> --version $REL_VERSION"
	entry="$(version_section "$tip" | sed '1d' | sed '/./,$!d')"
	[ -n "$entry" ] || echo "[rama] WARN: $QS_BR_CHANGELOG on $REL_RELEASE has no entry for $REL_VERSION" >&2
	echo "Release $REL_TAG ($REL_VERSION)"
	echo
	[ -z "$entry" ] || printf '%s\n\n' "$entry"
	echo "Plan: $(git merge-base --is-ancestor "$base" "$tip" || echo "rebase $REL_RELEASE onto $QS_BR_MAINLINE, ")ONE release commit on $REL_RELEASE (\"$(release_subject "$REL_TAG")\"), tag $REL_TAG local (not pushed), push $REL_RELEASE, open the pull request into $QS_BR_MAINLINE; $QS_BR_MAINLINE does not move"
	confirm "Open the pull request for $REL_VERSION as $REL_TAG?" || die "cancelled; nothing was changed"
	if ! publish_pr_built "$base"; then
		old="$tip"
		if ! git merge-base --is-ancestor "$base" "$tip"; then
			[ -n "$(git config "qs.publish.$REL_VERSION.from" 2>/dev/null || true)" ] ||
				git config "qs.publish.$REL_VERSION.from" "$(git rev-parse -q --verify "refs/remotes/origin/$REL_RELEASE" || echo "$old")"
			publish_rebase "$base"
			rebased=1
			tip="$(git rev-parse "refs/heads/$REL_RELEASE")"
		fi
		if ! publish_pr_build "$base" "$tip"; then
			if [ "$rebased" = 1 ]; then
				git checkout -q --detach
				git update-ref "refs/heads/$REL_RELEASE" "$old" "$tip"
				git config --unset "qs.publish.$REL_VERSION.from" 2>/dev/null || true
			fi
			git checkout -q "${start:-$REL_RELEASE}" 2>/dev/null || true
			die "the release commit on $REL_RELEASE failed (see the hook messages above); nothing was pushed"
		fi
		say "release commit on $REL_RELEASE: $(git rev-parse --short HEAD)"
	fi
	tip="$(git rev-parse "refs/heads/$REL_RELEASE")"
	publish_tag "$tip"
	publish_pr_push || die "push failed: the release commit and the local tag $REL_TAG are ready and $QS_BR_MAINLINE did not move. Fix the push and run git publicar --version $REL_VERSION again (it resumes)"
	say "pushed $REL_RELEASE (the tag $REL_TAG stays local)"
	body="$(git rev-parse --absolute-git-dir)/quality-suite/PUBLISH_PR_BODY"
	git log -1 --format=%B "$tip" >"$body"
	out="$(qs_pr_open "$REL_RELEASE" "$QS_BR_MAINLINE" "$(git log -1 --format=%s "$tip")" "$body")" ||
		die "the pull request could not be opened (see above); $REL_RELEASE and the local tag are kept. Run git publicar --version $REL_VERSION again (it resumes)"
	num="${out%% *}"
	url="${out#* }"
	git config "qs.publish.$REL_VERSION.pr" "$num $url"
	git config --unset "qs.publish.$REL_VERSION.from" 2>/dev/null || true
	git checkout -q "${start:-$QS_BR_MAINLINE}" 2>/dev/null || true
	say "pull request #$num opened: $url"
	say "when its checks are green, run: git publicar --version $REL_VERSION --completar"
	return 0
}
