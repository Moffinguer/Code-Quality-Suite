#!/usr/bin/env bash
# build-image.sh - build the base image and, optionally, a layer with the given languages.
#   build-image.sh <suite_dir> <image> [lang ...]      e.g. java python yaml/github-workflow
# No languages = base only (tools are then installed on demand by the hooks).
# A new suite version starts from the image of another version when both would install the same
# tools (same Dockerfile stage "toolbase"), so only the engine layers are new.
# QS_REBUILD=1 rebuilds the base from scratch and drops the tools. In a git checkout of the suite
# edits of the image inputs are detected without it (qs_ensure_image).
# After a successful build of code-quality-suite:<VERSION> the images and stopped containers of
# older versions are removed (qs_clean_old_images); QS_KEEP_OLD_IMAGES=1 keeps them.
#   build-image.sh --pin <suite_dir>   write base-image.lock with the digest of ubuntu:24.04 now
# QS_APT_SNAPSHOT=<YYYYMMDDTHHMMSSZ|off> overrides the apt snapshot date of the Dockerfile.
set -euo pipefail
if [ "${1:-}" = "--pin" ]; then
	docker pull -q ubuntu:24.04 >/dev/null
	docker image inspect --format '{{index .RepoDigests 0}}' ubuntu:24.04 >"${2:-.}/base-image.lock"
	echo "[build] pinned: $(cat "${2:-.}/base-image.lock") (rebuild with QS_REBUILD=1)"
	exit 0
fi
QUALITY_SUITE_DIR="$1"
QUALITY_SUITE_IMAGE="$2"
shift 2
. "${QUALITY_SUITE_DIR}/scripts/qs-docker-lib.sh"
trap qs_lock_release EXIT
if [ "${QS_REBUILD:-0}" = "1" ]; then
	docker image rm -f "$QS_BASE_IMAGE" "$QUALITY_SUITE_IMAGE" >/dev/null 2>&1 || true
fi
# qs_toolbase_layers: print the layer list of the Dockerfile stage "toolbase" of this suite.
# Arguments: none. Returns: 0, or the status of the build. Errors: docker's messages.
qs_toolbase_layers() (
	QS_BASE_IMAGE="${QUALITY_SUITE_IMAGE%:*}:toolbase"
	QS_BUILD_OPTS+=(--target toolbase)
	docker image rm "$QS_BASE_IMAGE" >/dev/null 2>&1 || true
	qs_build_base "" >/dev/null 2>&1 || exit 1
	docker image inspect -f '{{json .RootFS.Layers}}' "$QS_BASE_IMAGE"
	docker image rm "$QS_BASE_IMAGE" >/dev/null 2>&1 || true
)

# qs_reusable_image: print the image of the highest other version whose tools fit this suite.
# It must hold tools and start with exactly the layers of the current "toolbase" stage.
# Arguments: none. Returns: 0. Errors: none; prints nothing when no image fits.
qs_reusable_image() {
	local want="" have tag ver best="" best_ver=""
	while IFS= read -r tag; do
		case "${tag%:*}" in "${QUALITY_SUITE_IMAGE%:*}") ;; *) continue ;; esac
		case "${tag##*:}" in base-*) continue ;; esac
		ver="$(qs_tag_version "${tag##*:}")" || continue
		[ -n "$(qs_label "$tag" qs.langs)" ] || continue
		[ -n "$want" ] || want="$(qs_toolbase_layers)" || return 0
		[ -n "$want" ] || return 0
		have="$(docker image inspect -f '{{json .RootFS.Layers}}' "$tag" 2>/dev/null)" || continue
		case "$have" in "${want%]},"*) ;; *) continue ;; esac
		if [ -z "$best" ] || [ "$(qs_semver_cmp "$ver" "$best_ver")" = 1 ]; then
			best="$tag"
			best_ver="$ver"
		fi
	done <<<"$(qs_old_images)"
	printf '%s' "$best"
}

# qs_reuse_tools: when this version has no image yet, create it from a reusable one.
# Arguments: none. Returns: 0. Errors: none; a failure leaves no image, and it is built as new.
qs_reuse_tools() {
	local from fp
	docker image inspect "$QUALITY_SUITE_IMAGE" >/dev/null 2>&1 && return 0
	from="$(qs_reusable_image)"
	[ -n "$from" ] || return 0
	fp="$(qs_fingerprint)"
	echo "[build] reusing the tools of ${from}"
	qs_build_base "$fp" || return 0
	qs_lock
	# why the explicit refresh: a pinned copy has no fingerprint, so qs_ensure_image would take the
	# retagged image as current and keep the old engine
	if ! { docker tag "$from" "$QUALITY_SUITE_IMAGE" && qs_refresh_image "$fp"; }; then
		docker image rm "$QUALITY_SUITE_IMAGE" >/dev/null 2>&1 || true
	fi
	qs_unlock
}

[ "${QS_REBUILD:-0}" = "1" ] || qs_reuse_tools
qs_ensure_image
[ "$#" -gt 0 ] && qs_install_langs _global "$@"
echo "[build] ${QUALITY_SUITE_IMAGE} ready (tools for: $(qs_label "$QUALITY_SUITE_IMAGE" qs.langs))"
# why: the build succeeded (set -e stops above otherwise), so older images can go now without
# ever leaving the machine without a working one. Only the standard version tag cleans: a custom
# target (code-quality-suite:dev) is a side build. QS_KEEP_OLD_IMAGES=1 turns it off.
# shellcheck disable=SC2119 # why: no options on purpose; "$@" here would pass the language names
if [ "$QUALITY_SUITE_IMAGE" = "code-quality-suite:${QS_VERSION}" ]; then qs_clean_old_images; fi
