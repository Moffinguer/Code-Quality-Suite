#!/usr/bin/env bash
# develop.sh - flow check "develop": shape of every new commit on the mainline (HC4).
# A commit on develop is single-parent and one of: a release commit (subject
# 'chore(release): <tag>' with an optional ' (#n)', body line 'Refs: <v>/RELEASE -> develop', the
# tag must exist) or a bug-row commit ('Known-bug:' trailer, touching only KNOWN_BUGS.md). The only
# merge allowed is a link commit (fc_is_link): it changes no file and joins only release tags.
# A missing tag is "pending" on the push event (a notice, no finding) and an error in the weekly
# run (fc_weekly: the spec does not define another signal yet).
# Loaded by scripts/ci-flow-check.sh (fc_develop) and the pre-push stage (fc_develop_local).
# Needs scripts/flow-check-lib.sh. Mainline name: QS_BR_MAINLINE (default develop).
FC_DEVELOP_BUGS_FILE=KNOWN_BUGS.md

# fc_develop_tag_exists TAG: tell whether the release tag exists, plain, with a 'v' or with a suffix.
# Arguments: $1 the tag version as written in the subject. Return value: 0 exists, 1 not.
fc_develop_tag_exists() {
	local t="${1#v}" found
	found="$(git tag -l "$t" "v$t" "$t-*" 2>/dev/null)"
	[ -n "$found" ]
}

# fc_develop_commit C MAIN MODE: judge one commit of the mainline.
# Arguments: $1 commit sha, $2 mainline name, $3 mode: push (missing tag pending) or weekly.
# Output: findings through fc_finding; a pending notice on stdout. Return value: 0.
fc_develop_commit() {
	local c="$1" main="$2" mode="$3" short="${1:0:10}" parents subject body tag files hint
	hint="a commit on $main is a git publicar release commit or a git bug row commit"
	parents="$(git rev-list --parents -n1 "$c" | wc -w)"
	if [ "$parents" -gt 2 ]; then
		! fc_is_link "$c" || return 0
		fc_finding develop "$main" "commit $short is a merge commit (several parents)" "$hint; use a single-parent commit"
		return 0
	fi
	subject="$(git log -n1 --format=%s "$c")"
	body="$(git log -n1 --format=%B "$c")"
	if grep -Eq '^Known-bug: ' <<<"$body"; then
		files="$(git diff-tree --root --no-commit-id --name-only -r "$c")"
		[ "$files" = "$FC_DEVELOP_BUGS_FILE" ] ||
			fc_finding develop "$main" "bug-row commit $short touches more than $FC_DEVELOP_BUGS_FILE" "keep the row alone: git bug"
		return 0
	fi
	if [[ $subject =~ ^chore\(release\):\ ([^\ ]+)(\ \(#[0-9]+\))?$ ]]; then
		tag="${BASH_REMATCH[1]}"
		grep -qxF "Refs: ${tag#v}/RELEASE -> $main" <<<"$body" ||
			fc_finding develop "$main" "release commit $short lacks 'Refs: ${tag#v}/RELEASE -> $main'" "$hint"
		if ! fc_develop_tag_exists "$tag"; then
			if [ "$mode" = weekly ]; then
				fc_finding develop "$main" "release commit $short has no tag '$tag'" \
					"recreate it: git tag -a -m 'Release ${tag#v}' $tag $c && git push origin refs/tags/$tag"
			else
				fc_notice develop "$main" "tag $tag of release commit $short is pending"
			fi
		fi
		return 0
	fi
	fc_finding develop "$main" "commit $short ('$subject') is neither a release commit nor a bug row" "$hint"
	return 0
}

# fc_develop_run REF BEFORE AFTER REMOTE [WHERE]: judge the new commits when REF is the mainline.
# Arguments: as ci-flow-check.sh; WHERE is ci (default) or local. Skipped silently when
# QS_BR_FLOW is not squash; with a new develop (BEFORE all zeros) skipped with one notice.
# Return value: 0 (findings counted by fc_finding).
fc_develop_run() {
	local ref="$1" before="$2" after="$3" remote="${4:-origin}" where="${5:-ci}" main mode=push c
	declare -F qs_policy_load >/dev/null && qs_policy_load 2>/dev/null
	main="${QS_BR_MAINLINE:-develop}"
	[ "$ref" = "refs/heads/$main" ] || [ "$ref" = "$main" ] || return 0
	[ "${QS_BR_FLOW:-squash}" = squash ] || return 0 # why: the G1 shape is the squash flow's
	[ -n "$after" ] || after="$(git rev-parse -q --verify "refs/heads/$main" 2>/dev/null)" || return 0
	fc_weekly && mode=weekly
	if [ "$mode" = push ] && [ -z "${before//0/}" ] &&
		{ [ "$where" = ci ] || ! git rev-parse -q --verify "refs/remotes/$remote/$main" >/dev/null 2>&1; }; then
		fc_notice develop "$main" "$main created: its history is the baseline, not judged"
		return 0
	fi
	# why: a link whose first parent is another line would undo the releases of the old tip
	if [ "$mode" = push ] && [ -n "${before//0/}" ] && git merge-base --is-ancestor "$before" "$after" 2>/dev/null &&
		! git rev-list --first-parent "$after" | grep -x "$(git rev-parse "$before")" >/dev/null; then
		fc_finding develop "$main" "the old tip ${before:0:10} is not on the first-parent line of ${after:0:10}" \
			"keep $main as the first parent"
	fi
	while IFS= read -r c; do
		[ -n "$c" ] || continue
		fc_develop_commit "$c" "$main" "$mode"
	done < <(fc_commits "$before" "$after" "$remote" || true)
	return 0
}

# fc_develop REF BEFORE AFTER REMOTE: CI entry. Arguments and return value: see fc_develop_run.
fc_develop() {
	fc_develop_run "$@"
}

# fc_develop_local REF OLD NEW: pre-push entry. Arguments: full ref, old sha, new sha.
# Return value: 0 (the caller reads FC_FINDINGS).
fc_develop_local() {
	fc_develop_run "$1" "${2:-}" "${3:-}" origin local
}
