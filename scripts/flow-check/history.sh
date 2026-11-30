#!/usr/bin/env bash
# history.sh - CI flow check "history": merge shape of ORIGINAL branches, forbidden squash
# sources and forced pushes on shared refs. Loaded by scripts/ci-flow-check.sh.
# Uses the same engine functions as the pre-push hook (FG4), so the refusal text is the same.

# fc_history_load: load the branch-model library and policy once (defaults when no rules file).
# Arguments: none. Return value: 0. Errors: none.
fc_history_load() {
	[ -z "${FC_HISTORY_LOADED:-}" ] || return 0
	FC_HISTORY_LOADED=1
	# shellcheck source=/dev/null
	. "${QUALITY_SUITE_DIR}/scripts/git-flow-lib.sh"
	# shellcheck source=/dev/null
	. "${QUALITY_SUITE_DIR}/scripts/special-lib.sh"
	qs_policy_load
}

# fc_history_forbidden BRANCH NAME: tell whether a squash into BRANCH may not name NAME.
# Arguments: $1 the ORIGINAL receiving the squash, $2 the squashed branch name.
# Return value: 0 and the kind on stdout when forbidden (TESTING, SPIKE outside the subtree of
# $1, REVIEW, QUARANTINE, CHECKPOINT, ATTEMPT); 1 when allowed.
fc_history_forbidden() {
	local b="$1" name="$2" seg t
	if is_testing_branch "$name"; then
		echo TESTING
		return 0
	fi
	while IFS= read -r seg; do
		t="$(special_segment_type "$seg")"
		case "$t" in
		REVIEW | QUARANTINE | CHECKPOINT | ATTEMPT)
			echo "$t"
			return 0
			;;
		SPIKE)
			case "$name/" in "${b%/"$QS_BR_LEAF"}/"*) ;; *)
				echo SPIKE
				return 0
				;;
			esac
			;;
		esac
	done < <(tr '/' '\n' <<<"$name")
	return 1
}

# fc_history REF BEFORE AFTER REMOTE: check one pushed ref.
# Arguments: as every check (see ci-flow-check.sh). Findings: a merge that integrates a child
# into an ORIGINAL under flow squash (HC1), a squash naming a forbidden branch kind (HC2), a
# history rewrite of a shared ref (HC6).
# Return value: 0; findings go through fc_finding. A BEFORE the clone lacks is not checked.
fc_history() {
	local ref="$1" before="$2" after="$3" remote="${4:-origin}" leak b bad c name kind hint
	b="${ref#refs/heads/}"
	[ -n "$after" ] || after="$(git rev-parse "$ref^{commit}" 2>/dev/null)" || return 0
	fc_history_load
	hint="git fetch origin; from another branch 'git branch -f $b origin/$b'; integrate again with git integra from the main checkout (never force-push)"
	if is_parent_branch "$b" || is_mainline "$b"; then
		if [ -n "${before//0/}" ] && git cat-file -e "${before}^{commit}" 2>/dev/null &&
			! git merge-base --is-ancestor "$before" "$after"; then
			fc_finding history "$b" "is shared and the push rewrites its history (force-push)" "merge instead: git subir"
		fi
	fi
	# HC3: the shared pre-push function finds TESTING commits in the pushed range
	if [ "${QS_BR_ENFORCE:-block}" != off ] && ! is_testing_branch "$b" &&
		leak="$(testing_leak_in_range "$after" "$before" remotes)"; then
		fc_finding history "$b" "contains TESTING commit ${leak:0:10}: TESTING is a sandbox and never leaves it" "move the commits to their source branches with 'git testing repartir'"
	fi
	is_parent_branch "$b" || return 0
	[ "${QS_BR_FLOW:-squash}" = squash ] || return 0
	if bad="$(flow_merge_into_original "$b" "$after" "$before")"; then
		fc_finding history "$b" "gets a merge commit (${bad:0:10}) that integrates a branch: under flow squash it needs one single-parent commit from git integra" "$hint"
	fi
	while IFS= read -r c; do
		[ -n "$c" ] || continue
		while IFS= read -r name; do
			[ -n "$name" ] || continue
			# why: git elegir squashes the chosen attempt and marks it with 'Chosen-from: ATTEMPT-<n>'
			if kind="$(fc_history_forbidden "$b" "$name")" &&
				{ [ "$kind" != ATTEMPT ] || ! git log -n1 --format=%B "$c" | grep -q '^Chosen-from: ATTEMPT-[0-9]'; }; then
				fc_finding history "$b" "commit ${c:0:10} squashes '$name' ($kind), a branch kind that never goes into an ORIGINAL" "integrate only final branches"
			fi
		done < <(git log -n1 --format=%B "$c" | awk '$1 == "Squashed:" { print $2 }')
	done < <(fc_commits "$before" "$after" "$remote" || true)
	return 0
}
