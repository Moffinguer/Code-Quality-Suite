#!/usr/bin/env bash
# rama/publish-complete.sh - git publicar --completar (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only. STUB: wave 4 builds the body.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034

# qs_publish_pr_complete: land the pull request of a release (step 2 of delivery pr).
# Arguments: none yet (wave 4 defines them). Returns: never; it refuses with a clear message and
# exits through die, changing nothing.
qs_publish_pr_complete() {
	die "git publicar --completar is not built yet: set branches.delivery to push to publish with a direct push"
}
