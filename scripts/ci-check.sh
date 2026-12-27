#!/usr/bin/env bash
# ci-check.sh - run the suite in CHECK mode (never modifies) on the files changed against a
# base. Meant for CI. Uses the same image, rules file and engine as the hooks.
#   ci-check.sh [base_ref]        default origin/main
#   ALL=1 ci-check.sh             every tracked file (nightly)
#   ci-check.sh --push <ref> <before> <after>   the files a push changes (tip tree): an update
#       uses <before>; a new branch uses the merge base with its model parent on origin, else
#       origin/develop, else the empty tree; no file change -> "nothing new", exit 0, no Docker
# With a base (all modes but ALL=1) only the changed lines are judged, as pre-push does;
# QS_GATE_SCOPE=full judges the changed files whole.
# In CI, commit .quality-rules.json or provide it (QS_RULES_FILE=path) for identical results.
# Without QS_RULES_FILE, .github/quality-rules.json is used when the repository has it.
# why: shellcheck takes the run folder variables for changes made in the subshells that source the
# libraries; they are set by qs_run_dir_open in this shell
# shellcheck disable=SC2031
set -euo pipefail
QUALITY_SUITE_DIR="${QUALITY_SUITE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
. "${QUALITY_SUITE_DIR}/scripts/qs-docker-lib.sh"
. "${QUALITY_SUITE_DIR}/scripts/qs-common.sh"
PUSH=0
BASE=""
if [ "${1:-}" = "--push" ]; then
	PUSH=1
	[ "$#" -eq 4 ] || {
		echo "[ci] usage: ci-check.sh --push <ref> <before> <after>" >&2
		exit 2
	}
	PUSH_REF="$2"
	PUSH_BEFORE="$3"
	PUSH_AFTER="$4"
else
	BASE="${1:-origin/main}"
fi
REPO_ROOT="$(qs_repo_root)"
STATE="$(qs_state_dir)"
# why: the list of this run is its own, a hook or another check may run in this checkout
qs_run_dir_open "$STATE"
LIST="${QS_RUN_DIR}/files.lst"
BASE_REV="" # stays empty for ALL=1: whole files

# ci_push_base REF BEFORE AFTER: print the commit (or the empty tree) a push is compared with.
# Arguments: $1 pushed ref, $2 old tip (all zeros for a new ref), $3 new tip.
# Returns: 0, the object id on stdout.
ci_push_base() {
	local ref="$1" before="$2" after="$3" br parent="" cand mb
	if [ -n "${before//0/}" ] && git cat-file -e "${before}^{commit}" 2>/dev/null; then
		printf '%s' "$before"
		return 0
	fi
	br="${ref#refs/heads/}"
	if [ "$br" != "$ref" ]; then
		# why: the model parent lives in the flow library; load it in a subshell to keep its state out
		parent="$( (. "${QUALITY_SUITE_DIR}/scripts/git-flow-lib.sh" >/dev/null 2>&1 && parent_branch "$br" 2>/dev/null) || true)"
	fi
	for cand in "$parent" develop; do
		[ -n "$cand" ] || continue
		if git rev-parse -q --verify "origin/${cand}^{commit}" >/dev/null 2>&1; then
			mb="$(git merge-base "origin/${cand}" "$after" 2>/dev/null)" || continue
			printf '%s' "$mb"
			return 0
		fi
	done
	git hash-object -t tree /dev/null
}

# ci_gh_escape TEXT [property]: escape TEXT for a GitHub workflow command.
# Arguments: $1 the text; $2 "property" also escapes ':' and ',', which end a property value.
# Output: the escaped text. Returns: 0.
ci_gh_escape() {
	local t="${1//'%'/%25}"
	t="${t//$'\r'/%0D}"
	if [ "${2:-}" = property ]; then
		t="${t//:/%3A}"
		t="${t//,/%2C}"
	fi
	printf '%s' "$t"
}

# ci_finding_parse TEXT: split a finding without its "[qs:...]" prefix into file, line, column
# and message. Shapes: "file:line: msg", "file:line:col: msg", "file: msg" (the line may be named
# in msg as "line N col M" or "at line N, column M"). The file may hold spaces or a drive letter.
# Arguments: $1 the text. Sets CI_FILE, CI_LINE and CI_COL (empty when unknown) and CI_MSG.
# Returns: 0; 1 when the text names no file (a "file: msg" shape needs a file of the repository).
ci_finding_parse() {
	local text="${1%$'\r'}"
	local numbered='^(([A-Za-z]:)?[^:[:space:]][^:]*):([0-9]+):(([0-9]+):)?[[:space:]]*(.*)$'
	local plain='^(([A-Za-z]:)?[^:[:space:]][^:]*):[[:space:]]+(.*)$'
	local inside='(^| at )line ([0-9]+)(,? col(umn)? ([0-9]+))?'
	CI_LINE="" CI_COL=""
	if [[ $text =~ $numbered ]]; then
		CI_FILE="${BASH_REMATCH[1]}" CI_LINE="${BASH_REMATCH[3]}" CI_COL="${BASH_REMATCH[5]}" CI_MSG="${BASH_REMATCH[6]}"
	elif [[ $text =~ $plain ]]; then
		CI_FILE="${BASH_REMATCH[1]}" CI_MSG="${BASH_REMATCH[3]}"
	else
		return 1
	fi
	# why: tools run in the container on /workspace; GitHub wants repository paths with '/'
	CI_FILE="${CI_FILE//\\//}"
	CI_FILE="${CI_FILE#/workspace/}"
	CI_FILE="${CI_FILE#./}"
	[ -z "$CI_LINE" ] || return 0
	[ -f "${REPO_ROOT}/${CI_FILE}" ] || return 1
	if [[ $CI_MSG =~ $inside ]]; then
		CI_LINE="${BASH_REMATCH[2]}" CI_COL="${BASH_REMATCH[5]}"
	fi
	return 0
}

# ci_github_annotate: turn the engine findings "[qs:<lang>:<tool>] <finding>" on stdin into
# GitHub ::error annotations (rule = tool id) and append them to $GITHUB_STEP_SUMMARY as a
# Markdown table. Other lines pass through unchanged.
# Arguments: none. Returns: 0. Errors: none (without GITHUB_STEP_SUMMARY the table goes to /dev/null).
ci_github_annotate() {
	local line tool where hdr=0 re='^\[qs:[^]:]*:([^]]*)\] (.*)$'
	local sum="${GITHUB_STEP_SUMMARY:-/dev/null}"
	while IFS= read -r line; do
		if [[ $line =~ $re ]]; then
			tool="${BASH_REMATCH[1]}"
			if ci_finding_parse "${BASH_REMATCH[2]}"; then
				where="file=$(ci_gh_escape "$CI_FILE" property)${CI_LINE:+,line=$CI_LINE}${CI_COL:+,col=$CI_COL}"
				printf '::error %s::%s %s\n' "$where" "$tool" "$(ci_gh_escape "$CI_MSG")"
				if [ "$hdr" = 0 ]; then
					printf '| Tool | File | Line | Message |\n| --- | --- | --- | --- |\n' >>"$sum"
					hdr=1
				fi
				printf '| %s | %s | %s | %s |\n' "$tool" "${CI_FILE//|/\\|}" "$CI_LINE" "${CI_MSG//|/\\|}" >>"$sum"
				continue
			fi
		fi
		printf '%s\n' "$line"
	done
	return 0
}

if [ "$PUSH" = "1" ]; then
	if [ -z "${PUSH_AFTER//0/}" ]; then
		: >"$LIST"
	else
		pb="$(ci_push_base "$PUSH_REF" "$PUSH_BEFORE" "$PUSH_AFTER")"
		qs_changed_files "$REPO_ROOT" "$pb" "$PUSH_AFTER" >"$LIST"
		BASE_REV="$pb"
	fi
elif [ "${ALL:-0}" = "1" ]; then
	git -C "$REPO_ROOT" ls-files -z >"$LIST"
else
	# why: a missing base (shallow clone) must fail loudly, not pass with "nothing to verify"
	qs_ref_exists "${BASE}^{commit}" ||
		{
			echo "[ci] base '$BASE' not found (fetch it, or use fetch-depth: 0)" >&2
			exit 2
		}
	mb="$(git merge-base HEAD "$BASE")"
	qs_changed_files "$REPO_ROOT" "$mb" HEAD >"$LIST"
	BASE_REV="$mb"
fi
qs_read_list "$LIST"
if [ "${#QS_FILES[@]}" -eq 0 ]; then
	if [ "$PUSH" = "1" ]; then echo "[ci] nothing new"; else echo "[ci] nothing to verify"; fi
	exit 0
fi
echo "[ci] verifying ${#QS_FILES[@]} file(s) in check mode..."

QS_NO_PROMPT=1 "${QUALITY_SUITE_DIR}/scripts/ensure-langs.sh" "$QUALITY_SUITE_DIR" /dev/null "$QUALITY_SUITE_IMAGE" --from "$LIST"
if [ -z "${QS_RULES_FILE:-}" ] && [ -f "${REPO_ROOT}/.github/quality-rules.json" ]; then
	QS_RULES_FILE="${REPO_ROOT}/.github/quality-rules.json"
fi
RULES=()
if [ -n "${QS_RULES_FILE:-}" ] && [ -f "$QS_RULES_FILE" ]; then
	RULES=(-v "$(qs_hostpath "$(cd "$(dirname "$QS_RULES_FILE")" && pwd)/$(basename "$QS_RULES_FILE")"):/qs-rules.json:ro"
	-e QS_RULES=/qs-rules.json)
fi
SCOPE=()
if [ -n "$BASE_REV" ]; then
	qs_git_opts
	SCOPE=(${QS_GIT_OPTS[@]+"${QS_GIT_OPTS[@]}"} -e QS_BASE_REV="$BASE_REV" -e QS_GATE_SCOPE="${QS_GATE_SCOPE:-hunks}")
fi
qs_docker_opts
JOBS=()
[ -z "${QS_JOBS:-}" ] || JOBS=(-e QS_JOBS="$QS_JOBS")
docker run "${QS_DOCKER_OPTS[@]}" -e QUALITY_MODE=check -e QS_STATE=/qs-state -e QS_FILES_FROM="/qs-state/${QS_RUN_NAME}/files.lst" ${JOBS[@]+"${JOBS[@]}"} \
	${RULES[@]+"${RULES[@]}"} ${SCOPE[@]+"${SCOPE[@]}"} \
	-v "$(qs_hostpath "$REPO_ROOT"):/workspace:ro" -v "$(qs_hostpath "$STATE"):/qs-state" -w /workspace \
	"$QUALITY_SUITE_IMAGE" run |
	if [ "${QS_CI_FORMAT:-}" = "github" ]; then ci_github_annotate; else cat; fi
