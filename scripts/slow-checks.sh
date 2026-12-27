#!/usr/bin/env bash
# slow-checks.sh - the checks too slow for a commit, chosen in slow_checks.run of the rules file:
# coverage (diff-cover, warns under 80 % of the changed lines), dependencies (osv-scanner) and
# java_bugs (SpotBugs over compiled classes). They run in the suite image; each tool is installed
# the first time a project asks for it.
#   slow-checks.sh [BASE]                    changed lines = work tree against the merge base with
#                                            BASE (default origin/develop, else origin/main)
#   slow-checks.sh --publish BRANCH [BASE]   what git publicar runs: judge the tip of BRANCH; silent
#                                            when nothing is enabled
# Rules file: QS_RULES_FILE, else .github/quality-rules.json, else .quality-rules.json.
# Exit: 0 no error (warnings and "not checked" included), 1 a check failed, 2 bad use or settings.
set -euo pipefail

PUBLISH="" BASE=""
if [ "${1:-}" = "--publish" ]; then
	PUBLISH="${2:?--publish needs a branch}"
	shift 2
fi
BASE="${1:-}"
case "$BASE" in -*)
	echo "usage: slow-checks.sh [BASE] | --publish BRANCH [BASE]" >&2
	exit 2
	;;
esac

ROOT="$(git rev-parse --show-toplevel)"
ENV_FILE="$(git rev-parse --path-format=absolute --git-path hooks)/quality-suite.env"
# why: the env file is only known at run time
# shellcheck disable=SC1090
if [ -f "$ENV_FILE" ]; then
	set -a
	. "$ENV_FILE"
	set +a
fi
: "${QUALITY_SUITE_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
# shellcheck source=scripts/qs-docker-lib.sh
. "${QUALITY_SUITE_DIR}/scripts/qs-docker-lib.sh"
# shellcheck source=scripts/qs-common.sh
. "${QUALITY_SUITE_DIR}/scripts/qs-common.sh"

# off: end the run when no check is enabled; git publicar hears nothing about it.
# Arguments: none. Returns: never (exits 0).
off() {
	[ -n "$PUBLISH" ] || echo "[qs:slow] no slow check is enabled (slow_checks.run in the rules file)"
	exit 0
}

RULES="${QS_RULES_FILE:-}"
[ -n "$RULES" ] || { [ -f "${ROOT}/.github/quality-rules.json" ] && RULES="${ROOT}/.github/quality-rules.json"; } ||
	RULES="${ROOT}/.quality-rules.json"
# why: most projects enable nothing; they must not pay for Python or Docker here
grep -qs '"slow_checks"' "$RULES" || off
RULES="$(cd "$(dirname "$RULES")" && pwd)/$(basename "$RULES")"
RULES_MOUNT=(-v "$(qs_hostpath "$RULES"):/qs-rules.json:ro" -e QS_RULES=/qs-rules.json)

# plan: print what the settings ask for (engine/slow_checks.py plan), with the Python of the host
# or, without one, the one of the image.
# Arguments: none. Returns: the status of the engine; 2 means bad settings (already explained).
plan() {
	local py
	if py="$(qs_python)"; then
		"$py" "${QUALITY_SUITE_DIR}/engine/slow_checks.py" plan "$RULES"
	else
		qs_ensure_image >&2 && qs_docker_opts &&
			docker run "${QS_DOCKER_OPTS[@]}" "${RULES_MOUNT[@]}" --entrypoint python3 "$QUALITY_SUITE_IMAGE" \
				/opt/quality-suite/engine/slow_checks.py plan /qs-rules.json
	fi
}

trap qs_lock_release EXIT
planned="$(plan)" || exit 2
CHECKS=() TOOLS=() DB="" NETWORK=0
while read -r kind first second; do
	case "$kind" in
	check)
		CHECKS+=("$first")
		TOOLS+=("tool:${second}")
		;;
	db) DB="${first}${second:+ $second}" ;;
	network) NETWORK=1 ;;
	esac
done <<<"${planned//$'\r'/}"
[ "${#CHECKS[@]}" -gt 0 ] || off

HEAD_REV=HEAD REV=""
if [ -n "$PUBLISH" ]; then
	REV="$(git rev-parse -q --verify "refs/heads/${PUBLISH}^{commit}" ||
		git rev-parse -q --verify "refs/remotes/origin/${PUBLISH}^{commit}" || true)"
	# why: git publicar itself says that the branch is missing
	[ -n "$REV" ] || exit 0
	HEAD_REV="$REV"
	[ "$REV" = "$(git rev-parse HEAD)" ] ||
		echo "[qs:slow] note: coverage report and classes are those of this checkout, not of ${PUBLISH}"
fi
# why: a CI push gives zeros as the old tip of a new branch, and after a rewrite an old tip that
# no clone has
[ -n "${BASE//0/}" ] || BASE=""
[[ ! $BASE =~ ^[0-9a-f]{40}$ ]] || qs_ref_exists "${BASE}^{commit}" || BASE=""
if [ -n "$BASE" ]; then
	qs_ref_exists "${BASE}^{commit}" || {
		echo "[qs:slow] base '$BASE' not found (fetch it, or use fetch-depth: 0)" >&2
		exit 2
	}
	if [ -n "$PUBLISH" ] && qs_ref_exists "refs/remotes/origin/${BASE}"; then BASE="origin/${BASE}"; fi
else
	for cand in origin/develop origin/main develop main; do
		if qs_ref_exists "${cand}^{commit}"; then
			BASE="$cand"
			break
		fi
	done
fi

STATE="$(qs_state_dir)/slow-$$"
mkdir -p "$STATE"
trap 'qs_lock_release; rm -rf "$STATE"' EXIT
DIFF=()
if [ -n "$BASE" ] && mb="$(git merge-base "$BASE" "$HEAD_REV" 2>/dev/null)"; then
	git -C "$ROOT" -c core.quotepath=off diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ \
		"$mb" ${REV:+"$REV"} >"${STATE}/changes.diff"
	DIFF=(-e QS_SLOW_DIFF=/qs-state/changes.diff)
fi

qs_ensure_image
# why: a tool that cannot be installed must end as "not checked", not stop the other checks
qs_install_langs "${TOOLS[@]}" || true

COMMIT=()
if [ -n "$REV" ]; then
	qs_git_opts
	COMMIT=(${QS_GIT_OPTS[@]+"${QS_GIT_OPTS[@]}"} -e QS_SLOW_REV="$REV")
fi
DATABASE=()
if [ -n "$DB" ]; then
	case "$DB" in /* | [A-Za-z]:*) ;; *) DB="${ROOT}/${DB}" ;; esac
	[ ! -d "$DB" ] || DATABASE=(-v "$(qs_hostpath "$DB"):/qs-osv-db:ro" -e QS_SLOW_DB=/qs-osv-db)
fi

# run_slow CHECK: run one check in the suite image. Only dependencies gets a network, and only
# when the plan allows it (no downloaded database and no regulated data).
# Arguments: $1 check name. Returns: the status of the engine (or of docker).
run_slow() {
	local opts=() o skip=0 online=0
	[ "$1" != dependencies ] || online="$NETWORK"
	qs_docker_opts
	for o in "${QS_DOCKER_OPTS[@]}"; do
		if [ "$online" = 1 ]; then
			[ "$skip" = 0 ] || {
				skip=0
				continue
			}
			[ "$o" != --network ] || {
				skip=1
				continue
			}
		fi
		opts+=("$o")
	done
	[ "$online" = 0 ] || opts+=(${QS_BUILD_OPTS[@]+"${QS_BUILD_OPTS[@]}"})
	docker run "${opts[@]}" "${RULES_MOUNT[@]}" ${DIFF[@]+"${DIFF[@]}"} ${COMMIT[@]+"${COMMIT[@]}"} \
		${DATABASE[@]+"${DATABASE[@]}"} -e QS_SLOW_HOST_ROOT="$(qs_hostpath "$ROOT")" \
		-e QS_CI_FORMAT="${QS_CI_FORMAT:-}" \
		-v "$(qs_hostpath "$ROOT"):/workspace:ro" -v "$(qs_hostpath "$STATE"):/qs-state:ro" -w /workspace \
		--entrypoint python3 "$QUALITY_SUITE_IMAGE" /opt/quality-suite/engine/slow_checks.py run "$1"
}

rc=0
for check in "${CHECKS[@]}"; do
	run_slow "$check" || rc=1
done
exit "$rc"
