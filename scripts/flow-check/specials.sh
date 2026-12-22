#!/usr/bin/env bash
# specials.sh - flow check "specials": the 6.0.0 special branch rules, per new commit of a push.
# Loaded by scripts/ci-flow-check.sh (fc_specials) and by the pre-push stage (fc_specials_local).
# It reuses special_check_staged and special_kind of special-lib.sh (what pre-commit enforces);
# no rule is copied. FORMAT branches also get the format check in the suite image.

# fc_specials_load: make the branch-model and special-branch functions available.
# Return value: 0 when special_check_staged is usable; 1 when git-flow-lib.sh cannot be found.
fc_specials_load() {
	if ! declare -F special_check_staged >/dev/null 2>&1; then
		local lib="${QUALITY_SUITE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/git-flow-lib.sh"
		[ -f "$lib" ] || return 1
		# shellcheck source=/dev/null
		. "$lib"
	fi
	qs_policy_load
}

# fc_specials_commit BRANCH COMMIT: report the rule breaks of one commit of a special branch.
# Arguments: $1 branch name, $2 the commit. Output: one finding per broken rule (paths outside the
# type, CHANGELOG or README badge outside DOCS); the changed paths are left in FC_SP_FILES.
# Return value: 0. Merge commits are skipped (git makes them, as pre-commit does).
fc_specials_commit() {
	local b="$1" c="$2" f out line
	FC_SP_FILES=()
	[ "$(git rev-list --no-walk --count --min-parents=2 "$c")" = 0 ] || return 0
	while IFS= read -r -d '' f; do FC_SP_FILES+=("$f"); done < <(git diff-tree --root --no-commit-id --name-only -r -z --diff-filter=ACMRD "$c")
	[ "${#FC_SP_FILES[@]}" -gt 0 ] || return 0
	# why: special_check_staged compares the index with HEAD for the badge; here it is the commit
	# against its first parent, so the comparison is replaced inside this subshell only
	out="$(
		# shellcheck disable=SC2329 # why: special_check_staged calls it
		special_badge_changed() {
			local rx='<!-- qs:version -->.*<!-- /qs:version -->' old new
			old="$(git show "$c^:$QS_BR_README" 2>/dev/null | grep -o "$rx" || true)"
			new="$(git show "$c:$QS_BR_README" 2>/dev/null | grep -o "$rx" || true)"
			[ "$old" != "$new" ]
		}
		special_check_staged "$b" "${FC_SP_FILES[@]}" || true
	)"
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		fc_finding specials "$b@${c:0:10}" "$line" "move the change to the right branch (see branches.special)"
	done <<<"$out"
}

# fc_specials_format BRANCH TIP FILE...: run the format check of a FORMAT branch in the suite image.
# Arguments: $1 branch, $2 the tip, $3.. the files the push changed. Output: a notice when docker
# or the image is missing (never a silent pass); a finding when the check fails.
# Return value: 0.
fc_specials_format() {
	local b="$1" tip="$2" tree list rc=0 lib
	shift 2
	[ "$#" -gt 0 ] || return 0
	lib="${QUALITY_SUITE_DIR:-}/scripts/qs-docker-lib.sh"
	if [ ! -f "$lib" ]; then
		fc_notice specials "$b" "format check skipped: qs-docker-lib.sh not found"
		return 0
	fi
	# shellcheck source=/dev/null
	. "$lib"
	if ! qs_docker_ready; then
		fc_notice specials "$b" "format check skipped: docker is not available"
		return 0
	fi
	if ! docker image inspect "$QUALITY_SUITE_IMAGE" >/dev/null 2>&1; then
		fc_notice specials "$b" "format check skipped: the suite image $QUALITY_SUITE_IMAGE is not on this machine"
		return 0
	fi
	tree="$(mktemp -d)"
	list="$(mktemp -d)"
	git archive --format=tar "$tip" | tar -x -C "$tree"
	printf '%s\0' "$@" >"$list/files.lst"
	qs_docker_opts
	docker run "${QS_DOCKER_OPTS[@]}" -e QUALITY_MODE=check -e QS_STATE=/qs-state -e QS_FILES_FROM=/qs-state/files.lst \
		-e QS_BRANCH="$b" -e QS_GATE_LEVEL=format -v "$(qs_hostpath "$tree"):/workspace:ro" \
		-v "$(qs_hostpath "$list"):/qs-state" -w /workspace "$QUALITY_SUITE_IMAGE" run >/dev/null 2>&1 || rc=$?
	rm -rf "$tree" "$list"
	[ "$rc" = 0 ] || fc_finding specials "$b" "the format check fails on the files of the push" "run git formatear and push the result"
}

# fc_specials_check REF COMMITS FORMAT: judge the new commits of one pushed special branch.
# Arguments: $1 branch (refs/heads/ prefix optional), $2 the commits, one sha per line, $3 1 to
# run the format check of FORMAT branches (CI), 0 to skip it (pre-push already gates the files).
# Output: findings and notices. Return value: 0.
fc_specials_check() {
	local b="${1#refs/heads/}" commits="$2" withfmt="${3:-0}" kind c files=()
	fc_specials_load || {
		fc_finding specials "$b" "git-flow-lib.sh not found" "reinstall the suite"
		return 0
	}
	kind="$(special_kind "$b")"
	[ -n "$kind" ] || return 0
	while IFS= read -r c; do
		[ -n "$c" ] || continue
		fc_specials_commit "$b" "$c"
		files+=("${FC_SP_FILES[@]}")
	done <<<"$commits"
	if [ "$kind" = FORMAT ] && [ "$withfmt" = 1 ] && [ "${#files[@]}" -gt 0 ]; then
		fc_specials_format "$b" "$(printf '%s\n' "$commits" | tail -n1)" "${files[@]}"
	fi
}

# fc_specials REF BEFORE AFTER REMOTE: CI entry point of the check (see ci-flow-check.sh).
# Arguments: as the dispatcher. Return value: 0; findings are reported with fc_finding.
fc_specials() {
	local commits
	case "$1" in refs/tags/*) return 0 ;; esac
	commits="$(fc_commits "${2:-}" "${3:-}" "${4:-origin}")" || return 0
	fc_specials_check "$1" "$commits" 1
}

# fc_specials_local REF OLD NEW: pre-push entry point; the stage refuses the push on a finding.
# Arguments: $1 full ref, $2 old remote sha, $3 new sha. A deleted ref or a tag is skipped.
# Return value: 0; findings are reported with fc_finding.
fc_specials_local() {
	local commits
	[ -n "${3//0/}" ] || return 0
	case "$1" in refs/heads/*) ;; *) return 0 ;; esac
	[ "${QS_BR_ENFORCE:-block}" != off ] || return 0
	commits="$(fc_commits "$2" "$3" origin)" || return 0
	fc_specials_check "$1" "$commits" 0
}
