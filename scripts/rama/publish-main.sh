#!/usr/bin/env bash
# rama/publish-main.sh - git publicar --main (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034,SC1091
. "$DIR/forge/delivery.sh"
. "$DIR/forge/pr.sh"
. "$DIR/flow-check-lib.sh"

# _pm_tip: print the commit of a branch, preferring the tip on origin (after a fetch) and
# falling back to the local branch.
# Arguments: $1 branch. Output: the sha, or nothing when the branch exists nowhere. Returns: 0.
_pm_tip() {
	git rev-parse -q --verify "refs/remotes/origin/$1^{commit}" 2>/dev/null ||
		git rev-parse -q --verify "refs/heads/$1^{commit}" 2>/dev/null || true
}

# _pm_target: resolve the release-tagged develop commit that main must reach. The tag must
# exist and sit on the first-parent history of develop. Without a tag argument the newest
# version tag on that line is used (a linked tag is reachable, but main never moves to it).
# Arguments: $1 tag (may be empty), $2 develop tip. Output: "<tag> <sha>". Returns: 0; exits
# through die (nothing changed) when there is no such tag or it is not a first-parent commit.
_pm_target() {
	local tag="$1" dev="$2" sha
	if [ -z "$tag" ]; then
		tag="$(awk 'NR == FNR { line[$1]; next } ($2 in line) && !n++ { print $1 }' <(git rev-list --first-parent "$dev") \
			<(git for-each-ref --merged "$dev" --sort=-v:refname \
				--format='%(refname:strip=2) %(if)%(*objectname)%(then)%(*objectname)%(else)%(objectname)%(end)' refs/tags))"
		[ -n "$tag" ] || die "no release tag is reachable from ${QS_BR_MAINLINE:-develop}: pass the tag, git publicar --main <tag>; nothing was changed"
	fi
	sha="$(git rev-parse -q --verify "refs/tags/$tag^{commit}" || true)"
	[ -n "$sha" ] || die "the tag '$tag' does not exist; nothing was changed"
	git rev-list --first-parent "$dev" | grep -x "$sha" >/dev/null ||
		die "the tag '$tag' is not on the first-parent history of ${QS_BR_MAINLINE:-develop}: ${QS_BR_MAIN:-main} only follows release-tagged commits; nothing was changed"
	echo "$tag $sha"
}

# _pm_forward: fast-forward main on origin to a commit, with a lease on the value just read.
# Arguments: $1 target sha, $2 main tip read from origin (empty when main is new), $3 tag.
# Returns: 0 pushed or already there; exits through die when the push is refused.
_pm_forward() {
	local main="${QS_BR_MAIN:-main}"
	if [ "$1" = "$2" ]; then
		say "$main is already at the tag $3 ($(git rev-parse --short "$1")); nothing to do"
		return 0
	fi
	git push -q --force-with-lease="refs/heads/$main:$2" origin "$1:refs/heads/$main" ||
		die "the push of $main was refused (it moved on origin, or a rule refuses it); nothing was changed here"
	say "$main fast-forwarded to $3 ($(git rev-parse --short "$1"))"
}

# qs_publish_pr_main: move main to a tagged develop commit, or to the link commits right on top of
# it. Push mode: fast-forward push with a lease. Pr mode: open a pull request develop -> main (only
# when the develop tip is that commit); with --completar only the fast-forward is done and anything
# else is refused.
# Arguments: [--completar] [<tag>] (default tag: the newest one reachable from develop).
# Returns: 0 done; exits through die, changing nothing, when the tag is missing or not a
# first-parent develop commit, when main would not move by fast-forward, or when the delivery
# cannot be resolved.
qs_publish_pr_main() {
	local main="${QS_BR_MAIN:-main}" dev="${QS_BR_MAINLINE:-develop}" tag="" complete=0 a
	local devtip maintip target sha mode body num_url
	for a in "$@"; do
		case "$a" in
		--completar) complete=1 ;;
		-*) die "git publicar --main: unknown option '$a'" ;;
		*) tag="$a" ;;
		esac
	done
	git fetch -q --tags origin 2>/dev/null || true
	devtip="$(_pm_tip "$dev")"
	[ -n "$devtip" ] || die "'$dev' does not exist; nothing was changed"
	target="$(_pm_target "$tag" "$devtip")"
	tag="${target%% *}"
	# why: the link changes no file, and without it main would stay one commit behind develop
	sha="$(fc_link_top "${target##* }" "$devtip")"
	maintip="$(git rev-parse -q --verify "refs/remotes/origin/$main^{commit}" 2>/dev/null || true)"
	if [ -n "$maintip" ] && [ "$maintip" != "$sha" ] && ! git merge-base --is-ancestor "$maintip" "$sha"; then
		die "$main is not an ancestor of the tag $tag: moving it would not be a fast-forward; nothing was changed"
	fi
	mode="$(qs_delivery_resolve "$main" | sed -n 1p)" || die "the delivery of $main could not be resolved (see above); nothing was changed"
	if [ "$mode" = push ] || [ "$complete" = 1 ]; then
		_pm_forward "$sha" "$maintip" "$tag"
		return 0
	fi
	[ "$devtip" = "$sha" ] ||
		die "$dev has moved past the tag $tag: a pull request $dev -> $main would carry untagged commits; nothing was changed"
	if [ "$maintip" = "$sha" ]; then
		say "$main is already at the tag $tag; nothing to do"
		return 0
	fi
	body="$(mktemp)"
	printf 'Release %s: moves %s to the release-tagged commit %s.\nLand it only by fast-forward (git publicar --main --completar).\n' \
		"$tag" "$main" "$(git rev-parse --short "$sha")" >"$body"
	num_url="$(qs_pr_open "$dev" "$main" "chore(release): $tag to $main" "$body")" || {
		rm -f "$body"
		die "the pull request $dev -> $main could not be opened; nothing was changed"
	}
	rm -f "$body"
	say "pull request $dev -> $main opened: ${num_url#* }; when it is green run git publicar --main --completar $tag"
}
