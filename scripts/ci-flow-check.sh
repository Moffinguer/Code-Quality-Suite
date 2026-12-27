#!/usr/bin/env bash
# ci-flow-check.sh - run one flow check of CI against a pushed ref.
#   ci-flow-check.sh <check> --ref REF [--before SHA] [--after SHA] [--remote NAME]
# Loads scripts/flow-check/<check>.sh (and its <check>-*.sh parts, if any) and calls
# fc_<check> REF BEFORE AFTER REMOTE, then fc_<check>_<part> of every part file that defines it;
# the functions report through fc_finding. Pre-push entries are fc_<check>[_<part>]_local.
# The commit and branch policy is loaded first (.quality-rules.json, then QS_RULES_FILE).
# Exit: 0 no finding, 1 at least one finding, 2 usage error or unknown check.
# Environment: QS_FLOW_CHECK_DIR overrides the checks folder (tests); QS_CI_FORMAT=github.
set -euo pipefail
QUALITY_SUITE_DIR="${QUALITY_SUITE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
. "${QUALITY_SUITE_DIR}/scripts/qs-common.sh"
. "${QUALITY_SUITE_DIR}/scripts/flow-check-lib.sh"
QS_TAG="flow-check"

# usage_die MESSAGE...: print the message and the usage to stderr and exit 2.
usage_die() {
	echo "[$QS_TAG] $*" >&2
	echo "usage: ci-flow-check.sh <check> --ref REF [--before SHA] [--after SHA] [--remote NAME]" >&2
	exit 2
}

[ $# -ge 1 ] || usage_die "missing check name"
check="$1"
shift
ref="" before="" after="" remote="origin"
while [ $# -gt 0 ]; do
	[ $# -ge 2 ] || usage_die "option '$1' needs a value"
	case "$1" in
	--ref) ref="$2" ;;
	--before) before="$2" ;;
	--after) after="$2" ;;
	--remote) remote="$2" ;;
	*) usage_die "unknown option '$1'" ;;
	esac
	shift 2
done
[ -n "$ref" ] || usage_die "missing --ref"
case "$check" in
[a-z]*) ;;
*) usage_die "unknown check '$check'" ;;
esac
case "$check" in
*[!a-z0-9_-]*) usage_die "unknown check '$check'" ;;
esac

# why: loaded here, once, so that no check can read a setting before the rules file was applied
# shellcheck source=scripts/git-flow-lib.sh
. "${QUALITY_SUITE_DIR}/scripts/git-flow-lib.sh"
# why: a variable already set by the caller wins over the rules file
preset="$(env | grep -E '^QS_(BR|COMMIT)_[A-Z0-9_]*=' || true)"
qs_policy_load
while IFS= read -r setting; do
	[ -z "$setting" ] || export "${setting?}"
done <<<"$preset"

dir="${QS_FLOW_CHECK_DIR:-${QUALITY_SUITE_DIR}/scripts/flow-check}"
[ -f "$dir/$check.sh" ] || usage_die "unknown check '$check' (no $dir/$check.sh)"
# shellcheck source=/dev/null
. "$dir/$check.sh"
# why: a check may split into parts; later tasks only add files, never edit this loop
for part in "$dir/$check"-*.sh; do
	[ -f "$part" ] || continue
	# shellcheck source=/dev/null
	. "$part"
done
fn="fc_${check//-/_}"
declare -F "$fn" >/dev/null || usage_die "check '$check' defines no function $fn"

"$fn" "$ref" "$before" "$after" "$remote"
for part in "$dir/$check"-*.sh; do
	[ -f "$part" ] || continue
	pfn="fc_$(basename "$part" .sh | tr - _)"
	if declare -F "$pfn" >/dev/null; then "$pfn" "$ref" "$before" "$after" "$remote"; fi
done
fc_status
