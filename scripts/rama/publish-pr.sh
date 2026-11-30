#!/usr/bin/env bash
# rama/publish-pr.sh - git publicar step 1 with branches.delivery = pr (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only. STUB: wave 4 builds the body.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034

# qs_publish_pr_open: publish a release through a pull request (tag local, RELEASE pushed, PR
# opened, develop untouched).
# Arguments: none yet (wave 4 defines them). Returns: never; it refuses with a clear message and
# exits through die, changing nothing.
qs_publish_pr_open() {
	die "publishing through a pull request is not built yet: set branches.delivery to push to publish with a direct push"
}
