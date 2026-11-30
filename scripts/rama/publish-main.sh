#!/usr/bin/env bash
# rama/publish-main.sh - git publicar --main (module of git-rama.sh).
# Sourced by rama/publish.sh; defines functions only. STUB: wave 4 builds the body.
# why: set -euo pipefail and the helpers (die, say) come from git-rama.sh
# shellcheck disable=SC2034

# qs_publish_pr_main: move main to a tagged develop commit (push mode: ff push; pr mode: a pull
# request develop -> main).
# Arguments: none yet (wave 4 defines them). Returns: never; it refuses with a clear message and
# exits through die, changing nothing.
qs_publish_pr_main() {
	die "git publicar --main is not built yet: set branches.delivery to push to publish with a direct push"
}
