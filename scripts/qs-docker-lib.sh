#!/usr/bin/env bash
# qs-docker-lib.sh - shared host helpers for the hooks and scripts (sourced, not executed).
# Needs: QUALITY_SUITE_DIR, QUALITY_SUITE_IMAGE (defaults below), git, docker.
# Windows (Git Bash): MSYS path conversion is off for docker calls, so every host path given
# to docker.exe goes through qs_hostpath (C:/... form). File lists travel in NUL-separated
# files, never on the command line (Windows caps it at 32K characters).

QS_VERSION="$(tr -d '[:space:]' <"${QUALITY_SUITE_DIR}/VERSION" 2>/dev/null || echo latest)"
# why: one image per suite version, shared by every repository on this machine; the tag follows
# the suite folder at run time, so updating the suite moves every repository to the new image.
# A tag frozen by an older install.sh (code-quality-suite:<other version>) is ignored.
case "${QUALITY_SUITE_IMAGE:-}" in
code-quality-suite:[0-9]*) [ "${QUALITY_SUITE_IMAGE#*:}" = "$QS_VERSION" ] || QUALITY_SUITE_IMAGE="" ;;
esac
: "${QUALITY_SUITE_IMAGE:=code-quality-suite:${QS_VERSION}}"
QS_BASE_IMAGE="${QUALITY_SUITE_IMAGE%:*}:base-${QS_VERSION}"
QS_MAX_LAYERS="${QS_MAX_LAYERS:-40}"
QS_IMAGE_LABEL="org.opencontainers.image.title=code-quality-suite" # set by the Dockerfile
# Network of the image builds (tool downloads). Behind a corporate proxy, set the proxy in Docker
# Desktop (Settings > Resources > Proxies) or ~/.docker/config.json; QS_BUILD_NETWORK=host only
# when the proxy listens on this machine's localhost.
QS_BUILD_OPTS=()
if [ -n "${QS_BUILD_NETWORK:-}" ]; then QS_BUILD_OPTS=(--network "$QS_BUILD_NETWORK"); fi
# per-user state shared by all repositories: install lock, list of installed repositories
QS_HOME="${QS_HOME:-${HOME:-/tmp}/.config/code-quality-suite}"

# why: Git Bash rewrites /paths in the arguments of native programs, which breaks container paths;
# conversion is off for docker alone, so git, python and gh still receive their paths converted.
# The wrapper exists only where docker does, so `command -v docker` keeps telling the truth.
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*)
	if type -P docker >/dev/null; then
		# docker [ARGUMENT...]: run the docker CLI of PATH with MSYS path conversion off.
		# Arguments: those of docker. Returns: the status of docker. Errors: docker's messages.
		docker() { MSYS_NO_PATHCONV=1 command docker "$@"; }
	fi
	;;
esac

# qs_hostpath PATH: print PATH in the form docker.exe accepts (C:/... through cygpath -m).
# Arguments: $1 path. Returns: 0. Errors: none; without cygpath the path is printed unchanged.
qs_hostpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# qs_repo_root: print the top folder of the current git repository.
# Arguments: none. Returns: the status of git rev-parse. Errors: git's message on stderr outside a repository.
qs_repo_root() { git rev-parse --show-toplevel; }
# qs_state_dir: print the quality-suite state folder inside the git directory of this repository.
# Arguments: none. Returns: 0. Errors: git's message on stderr outside a repository; the path is then wrong.
qs_state_dir() { echo "$(git rev-parse --absolute-git-dir)/quality-suite"; }
# qs_label IMAGE LABEL: print the value of one Docker label of a local image.
# Arguments: $1 image; $2 label key. Returns: 0. Errors: none; an unknown image or label prints nothing.
qs_label() { docker image inspect -f "{{ index .Config.Labels \"$2\" }}" "$1" 2>/dev/null || true; }

# Print the files a diff adds or changes, NUL-separated (a renamed file by its new name). A file whose
# only change is its mode is left out: its content was already judged, and the whole file would
# count as changed.
# Arguments: $1 the repository folder; then the git diff arguments that select the two sides
# (--cached, or two revisions). Returns: 0, or git's status when the diff fails.
qs_changed_files() {
	local dir="$1" meta path
	shift
	git -C "$dir" diff --raw -z --abbrev=40 --diff-filter=ACMR "$@" | while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
		case "$meta" in *" R"* | *" C"*) IFS= read -r -d '' path ;; esac # rename/copy: source, then target
		# meta is ":<old mode> <new mode> <old sha> <new sha> <status>", every field of fixed width
		case "$meta" in *" M") [ "${meta:15:40}" != "${meta:56:40}" ] || continue ;; esac
		printf '%s\0' "$path"
	done
}

# Read a NUL-separated list file into the QS_FILES array (names with spaces/accents are safe).
qs_read_list() {
	QS_FILES=()
	local f
	while IFS= read -r -d '' f; do if [ -n "$f" ]; then QS_FILES+=("$f"); fi; done <"$1"
}

# Machine-wide lock around image changes: images are built without it and published with it, so two
# repositories cannot drop each other's tools. mkdir is atomic everywhere (Git Bash included).
# Re-entrant; a lock whose process is gone, or older than QS_LOCK_STALE seconds (default 3600), is
# taken over. Scripts call qs_lock_release on EXIT.
QS_LOCK_DEPTH=0
# qs_lock: take the machine-wide image lock, waiting while another repository holds it.
# Arguments: none. Returns: 0 once the lock is held. Errors: none; a stale lock is taken over.
qs_lock() {
	local d="$QS_HOME/image.lock" pid since waited=0
	QS_LOCK_DEPTH=$((QS_LOCK_DEPTH + 1))
	[ "$QS_LOCK_DEPTH" -gt 1 ] && return 0
	mkdir -p "$QS_HOME"
	until mkdir "$d" 2>/dev/null; do
		pid="$(cat "$d/pid" 2>/dev/null || true)"
		since="$(cat "$d/since" 2>/dev/null || date +%s)"
		if { [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; } || [ $(($(date +%s) - since)) -gt "${QS_LOCK_STALE:-3600}" ]; then
			if [ -n "$pid" ]; then
				qs_lock_break "$d" pid "$pid" && continue
			else
				qs_lock_break "$d" since "$since" && continue
			fi
		fi
		[ "$waited" = 0 ] && echo "[quality-suite] Another repository is changing the image (pid ${pid:-?}); waiting..." >&2
		waited=1
		sleep 2
	done
	echo "$$" >"$d/pid"
	date +%s >"$d/since"
}

# qs_lock_break DIR FILE VALUE: remove the stale lock DIR. Only one waiter can: it renames FILE of
# the lock, which is atomic, and gives it back when a new owner had written it meanwhile.
# Arguments: $1 lock folder; $2 pid, or since when the lock has no pid; $3 the content found stale.
# Returns: 0 when this process removed the lock, 1 when it must keep waiting.
qs_lock_break() {
	local claim="$1/claim.$$"
	mv "$1/$2" "$claim" 2>/dev/null || return 1
	if [ "$(cat "$claim" 2>/dev/null)" != "$3" ]; then
		mv "$claim" "$1/$2" 2>/dev/null || true
		return 1
	fi
	rm -rf "$1"
}
# qs_unlock: leave one level of the image lock; the lock folder is removed at the outermost level.
# Arguments: none. Returns: 0. Errors: none; does nothing when the lock is not held.
qs_unlock() {
	[ "$QS_LOCK_DEPTH" -gt 0 ] || return 0
	QS_LOCK_DEPTH=$((QS_LOCK_DEPTH - 1))
	[ "$QS_LOCK_DEPTH" -gt 0 ] || rm -rf "$QS_HOME/image.lock"
}
# qs_lock_release: drop the image lock whatever its depth (scripts call it on EXIT).
# Arguments: none. Returns: 0. Errors: none.
qs_lock_release() {
	[ "$QS_LOCK_DEPTH" -gt 0 ] && rm -rf "$QS_HOME/image.lock"
	QS_LOCK_DEPTH=0
}

# Suite images of other versions still on disk (after an update), one per line.
qs_old_images() {
	docker image ls --filter "label=$QS_IMAGE_LABEL" --format '{{.Repository}}:{{.Tag}}' 2>/dev/null |
		grep -v -e ':<none>$' -e ':tmp-[0-9-]*$' | grep -vxF -e "$QUALITY_SUITE_IMAGE" -e "$QS_BASE_IMAGE" || true
}

# Compare two semantic versions (MAJOR.MINOR.PATCH with an optional -prerelease).
# Pure bash: the BSD sort of macOS has no reliable -V.
#   qs_semver_cmp <a> <b>
# Output: -1 (a < b), 0 (equal) or 1 (a > b). A prerelease is lower than its release
# (4.2.0-rc1 < 4.2.0). Exit status: 0 on success; 2 (and no output) if either side is not semver.
qs_semver_cmp() {
	local re='^([0-9]+)\.([0-9]+)\.([0-9]+)(-([0-9A-Za-z.-]+))?$'
	local -a na nb ia ib
	local pa pb i x y
	[[ $1 =~ $re ]] || return 2
	na=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}")
	pa="${BASH_REMATCH[5]}"
	[[ $2 =~ $re ]] || return 2
	nb=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}")
	pb="${BASH_REMATCH[5]}"
	for i in 0 1 2; do
		x=$((10#${na[$i]}))
		y=$((10#${nb[$i]}))
		if [ "$x" -ne "$y" ]; then
			[ "$x" -lt "$y" ] && echo -1 || echo 1
			return 0
		fi
	done
	if [ "$pa" = "$pb" ]; then
		echo 0
		return 0
	fi
	if [ -z "$pa" ]; then
		echo 1
		return 0
	fi
	if [ -z "$pb" ]; then
		echo -1
		return 0
	fi
	IFS=. read -r -a ia <<<"$pa"
	IFS=. read -r -a ib <<<"$pb"
	for ((i = 0; i < ${#ia[@]} && i < ${#ib[@]}; i++)); do
		x="${ia[$i]}"
		y="${ib[$i]}"
		[ "$x" = "$y" ] && continue
		case "$x$y" in
		*[!0-9]*)
			# why: SemVer 11.4: numeric identifiers rank below alphanumeric ones, those compare as text
			if [ -z "${x//[0-9]/}" ]; then
				echo -1
				return 0
			fi
			if [ -z "${y//[0-9]/}" ]; then
				echo 1
				return 0
			fi
			if [[ $x < $y ]]; then echo -1; else echo 1; fi
			return 0
			;;
		*)
			if [ "$((10#$x))" -lt "$((10#$y))" ]; then echo -1; else echo 1; fi
			return 0
			;;
		esac
	done
	if [ "${#ia[@]}" -lt "${#ib[@]}" ]; then echo -1; elif [ "${#ia[@]}" -gt "${#ib[@]}" ]; then echo 1; else echo 0; fi
}

# Version of a suite image tag: `4.0.2` and `base-4.0.2` both give 4.0.2.
#   qs_tag_version <tag>          (the tag only, without the repository)
# Output: the version. Exit status: 0; 1 (and no output) when the tag is not a version tag
# (wt-textot, dev, latest).
qs_tag_version() {
	local v="${1#base-}"
	qs_semver_cmp "$v" "$v" >/dev/null || return 1
	printf '%s\n' "$v"
}

# Is Docker usable? Silent, for callers that must skip image work when it is not.
# Exit status: 0 only if `docker` is on PATH and `docker info` succeeds; 1 otherwise.
qs_docker_ready() {
	command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1
}

# Installed repositories that still exist (from $QS_HOME/repos.list), one path per line.
# Exit status: always 0.
qs_repos() {
	[ -f "$QS_HOME/repos.list" ] || return 0
	local r
	while IFS= read -r r; do
		[ -n "$r" ] && git -C "$r" rev-parse --git-dir >/dev/null 2>&1 && printf '%s\n' "$r"
	done <"$QS_HOME/repos.list"
	return 0
}

# Suite folder a repository points to (QUALITY_SUITE_DIR of its quality-suite.env).
#   qs_repo_suite <repo>
# Output: the folder, or nothing when the repository has no suite env. Exit status: always 0.
qs_repo_suite() {
	local env
	env="$(git -C "$1" rev-parse --path-format=absolute --git-path hooks 2>/dev/null)/quality-suite.env"
	sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$env" 2>/dev/null | sed -n 1p
}

# Suite version used by each installed repository, as `<version><TAB><repo>` lines. Only
# repositories whose suite folder still has a VERSION file count. Exit status: always 0.
qs_repo_versions() {
	local r s v
	while IFS= read -r r; do
		s="$(qs_repo_suite "$r")"
		[ -n "$s" ] && [ -f "$s/VERSION" ] || continue
		v="$(tr -d '[:space:]' <"$s/VERSION")"
		printf '%s\t%s\n' "$v" "$r"
	done < <(qs_repos)
	return 0
}

# Suite versions that installed repositories still reference, one per line, without
# duplicates. Exit status: always 0.
qs_versions_in_use_by_repos() {
	qs_repo_versions | cut -f1 | awk '!seen[$0]++'
}

# Remove the images and stopped containers of other suite versions (see qs_clean_old_images).
# Internal: runs with the lock held and Docker known to work.
#   qs_clean_run <all 0|1> <dry 0|1>
# Exit status: always 0 (a failed removal is reported as a warning, never fails the caller).
qs_clean_run() {
	local all="$1" dry="$2" repo="${QUALITY_SUITE_IMAGE%:*}"
	local tags ctrs tag name ver cmp cid cimg cstate user lvl text
	local running="" stopped="" kept="" rm_tags="" n_img=0 n_ct=0 repos_ver
	# why: Docker's reference filter also matches look-alikes (host/<repo>); keep the exact repository
	tags="$(docker image ls "$repo" --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | tr -d '\r' | grep -v ':<none>$' |
		awk -v r="$repo" '{ i = match($0, /:[^:\/]*$/); if (i > 0 && substr($0, 1, i - 1) == r) print }' || true)"
	ctrs="$(docker ps -a --filter "label=$QS_IMAGE_LABEL" --format '{{.ID}}\t{{.Image}}\t{{.State}}' 2>/dev/null | tr -d '\r' || true)"
	repos_ver="$(qs_repo_versions)"
	while IFS=$'\t' read -r cid cimg cstate; do
		[ -n "$cid" ] || continue
		# why: only containers of the exact suite repository are ever removed
		case "$cimg" in "${repo}":*) ;; *) continue ;; esac
		case "$cstate" in
		running | restarting | paused) running="${running}${cimg} ${cid}"$'\n' ;;
		exited | created | dead) stopped="${stopped}${cid}"$'\n' ;;
		esac
	done <<<"$ctrs"
	while IFS= read -r tag; do
		[ -n "$tag" ] || continue
		name="${tag##*:}"
		case "$name" in
		tmp-*)
			# why: a build in progress keeps its tag; a killed one leaves it behind
			user="${name#tmp-}"
			kill -0 "${user%%-*}" 2>/dev/null || rm_tags="${rm_tags}${tag}"$'\n'
			continue
			;;
		esac
		if ! ver="$(qs_tag_version "$name")"; then
			kept="${kept}note|${tag} (not a version tag; remove it by hand: docker image rm ${tag})"$'\n'
			continue
		fi
		cmp="$(qs_semver_cmp "$ver" "$QS_VERSION")"
		if [ "$all" != 1 ]; then
			if [ "$cmp" = 0 ]; then continue; fi
			if [ "$cmp" = 1 ]; then
				kept="${kept}note|${tag} (newer than ${QS_VERSION})"$'\n'
				continue
			fi
		fi
		cid="$(printf '%s' "$running" | awk -v t="$tag" '$1 == t && !n++ { print $2 }')"
		if [ -n "$cid" ]; then
			kept="${kept}WARN|${tag}: container ${cid} is running (run the cleanup again when it ends: git actualizar-suite)"$'\n'
			continue
		fi
		if [ "$all" != 1 ]; then
			user="$(printf '%s' "$repos_ver" | awk -F'\t' -v v="$ver" '$1 == v && !n++ { print $2 }')"
			if [ -n "$user" ]; then
				kept="${kept}note|${tag}: used by ${user} (git actualizar-suite moves every repository to ${QS_VERSION})"$'\n'
				continue
			fi
		fi
		rm_tags="${rm_tags}${tag}"$'\n'
	done <<<"$tags"
	while IFS='|' read -r lvl text; do
		[ -n "$lvl" ] || continue
		if [ "$dry" = 1 ]; then
			echo "kept: ${text}"
		elif [ "$lvl" = WARN ]; then
			echo "[quality-suite] WARN: kept ${text}" >&2
		else echo "[quality-suite] note: kept ${text}"; fi
	done <<<"$kept"
	if [ "$dry" = 1 ]; then
		while IFS= read -r tag; do [ -z "$tag" ] || echo "would remove: ${tag}"; done <<<"$rm_tags"
		while IFS= read -r cid; do [ -z "$cid" ] || echo "would remove: stopped container ${cid}"; done <<<"$stopped"
		return 0
	fi
	# why: no -f anywhere: a running container or an image in use is refused by Docker itself
	while IFS= read -r cid; do
		[ -n "$cid" ] || continue
		if docker rm "$cid" >/dev/null 2>&1; then
			n_ct=$((n_ct + 1))
		else echo "[quality-suite] WARN: could not remove container ${cid}" >&2; fi
	done <<<"$stopped"
	while IFS= read -r tag; do
		[ -n "$tag" ] || continue
		if docker image rm "$tag" >/dev/null 2>&1; then
			n_img=$((n_img + 1))
		else echo "[quality-suite] WARN: could not remove ${tag} (in use?); it stays on disk" >&2; fi
	done <<<"$rm_tags"
	# why: each moved tag leaves its tool layers dangling; the label filter keeps this to the suite
	docker image prune -f --filter "label=$QS_IMAGE_LABEL" >/dev/null 2>&1 || true
	if [ $((n_img + n_ct)) -gt 0 ]; then
		echo "[quality-suite] removed ${n_img} old image(s) and ${n_ct} stopped container(s)"
	fi
	return 0
}

# Remove the Docker images and stopped containers of other suite versions, so projects use the
# newest image and the disk space comes back. Only the suite repository is touched. Version tags
# are compared by semver; other tags (wt-textot) are kept with a note. Running containers are
# never stopped or removed and their image is kept with a warning. Never uses -f.
#   qs_clean_old_images [--all] [--dry-run]
# Default: remove older versions only; a newer one, and one that another registered repository
# still uses, are kept. --all (git actualizar-suite): remove every other version, the current
# one too (it is rebuilt), and the ones registered repositories use. --dry-run: print the plan
# (`would remove:` / `kept:` lines) and change nothing.
# Env: QS_KEEP_OLD_IMAGES=1 turns the cleanup off. Silent when Docker is not usable; does
# nothing (one note) when the current version is not semver.
# Exit status: 0 always, even if a removal fails; 2 for an unknown option.
qs_clean_old_images() {
	local all=0 dry=0 arg
	for arg in "$@"; do
		case "$arg" in
		--all) all=1 ;;
		--dry-run) dry=1 ;;
		*)
			echo "qs_clean_old_images: unknown option: $arg" >&2
			return 2
			;;
		esac
	done
	qs_docker_ready || return 0
	if [ "${QS_KEEP_OLD_IMAGES:-0}" = 1 ]; then
		echo "[quality-suite] old images kept (QS_KEEP_OLD_IMAGES=1)"
		return 0
	fi
	if ! qs_semver_cmp "$QS_VERSION" "$QS_VERSION" >/dev/null; then
		echo "[quality-suite] old images kept (suite version '${QS_VERSION}' is not a release version)"
		return 0
	fi
	[ "$dry" = 1 ] || qs_lock
	qs_clean_run "$all" "$dry"
	[ "$dry" = 1 ] || qs_unlock
	return 0
}

# why: a git checkout of the suite changes under the same version, so its images record the content
# of what the build takes; a pinned copy never changes and is not checked. No process per file.
# qs_fingerprint: print the id of the image inputs of a suite git checkout.
# Arguments: none. Returns: 0. Errors: none; prints nothing for a pinned copy or when git fails.
qs_fingerprint() {
	[ -e "${QUALITY_SUITE_DIR}/.git" ] || return 0
	(
		cd "$QUALITY_SUITE_DIR" || exit 0
		unset GIT_DIR GIT_WORK_TREE
		export LC_ALL=C
		shopt -s dotglob nullglob
		set -- VERSION .dockerignore Dockerfile base-image.lock engine registry/registry.json schema config install/qs-install
		files=()
		while [ "$#" -gt 0 ]; do
			p="$1"
			shift
			if [ -d "$p" ]; then
				[ "${p##*/}" = __pycache__ ] || set -- "$p"/* "$@"
			elif [ -f "$p" ]; then
				files+=("$p")
			fi
		done
		ids="$(printf '%s\n' "${files[@]}" | git hash-object --no-filters --stdin-paths)" || exit 0
		printf '%s\n' "${files[@]}" "$ids" | git hash-object --stdin
	) 2>/dev/null || true
}

# qs_image_current IMAGE FINGERPRINT: does the image exist and hold those inputs?
# Arguments: $1 image; $2 fingerprint, empty to accept any content. Returns: 0 yes, 1 no.
qs_image_current() {
	local have
	have="$(docker image inspect -f '{{ index .Config.Labels "qs.inputs" }}' "$1" 2>/dev/null)" || return 1
	[ -z "$2" ] || [ "$have" = "$2" ]
}

# qs_tmp_tag: print a tag of its own for an image that is built before it is published.
# Arguments: none. Returns: 0.
qs_tmp_tag() { printf '%s:tmp-%s-%s' "${QUALITY_SUITE_IMAGE%:*}" "$$" "$RANDOM"; }

# qs_image_id IMAGE: print the id of a local image.
# Arguments: $1 image. Returns: 0. Errors: none; an unknown image prints nothing.
qs_image_id() { docker image inspect -f '{{.Id}}' "$1" 2>/dev/null || true; }

# qs_publish SOURCE IMAGE [PREVIOUS]: under the lock, give IMAGE the content of SOURCE and drop the
# temporary tag SOURCE. With PREVIOUS (the id IMAGE had when SOURCE was built, empty when it did
# not exist) nothing is published if IMAGE changed since.
# Arguments: $1 temporary tag or base image; $2 image; $3 optional previous id.
# Returns: 0 published, 2 IMAGE changed (build again), 1 docker tag failed.
qs_publish() {
	local rc=0
	qs_lock
	if [ "$#" -gt 2 ] && [ "$(qs_image_id "$2")" != "$3" ]; then
		rc=2
	else
		docker tag "$1" "$2" || rc=1
	fi
	qs_unlock
	case "$1" in *:tmp-*) docker image rm "$1" >/dev/null 2>&1 || true ;; esac
	return "$rc"
}

# Build the base image (engine + installer only) when missing or built from other inputs.
#   qs_build_base [fingerprint]
qs_build_base() {
	local nc=()
	[ "${QS_REBUILD:-0}" = "1" ] && nc=(--no-cache)
	if qs_image_current "$QS_BASE_IMAGE" "${1:-}"; then return 0; fi
	# why: reproducible base: the Ubuntu digest in base-image.lock and a fixed apt snapshot date
	local args=() lock="${QUALITY_SUITE_DIR}/base-image.lock"
	[ -s "$lock" ] && args+=(--build-arg "UBUNTU_IMAGE=$(tr -d '[:space:]' <"$lock")")
	[ -n "${1:-}" ] && args+=(--label "qs.inputs=$1")
	[ -n "${QS_APT_SNAPSHOT:-}" ] && args+=(--build-arg "QS_APT_SNAPSHOT=${QS_APT_SNAPSHOT}")
	echo "[quality-suite] Building base image ${QS_BASE_IMAGE}..." >&2
	local tmp old
	tmp="$(qs_tmp_tag)"
	docker build ${nc[@]+"${nc[@]}"} ${QS_BUILD_OPTS[@]+"${QS_BUILD_OPTS[@]}"} ${args[@]+"${args[@]}"} -q -t "$tmp" "$(qs_hostpath "$QUALITY_SUITE_DIR")" >/dev/null || return 1
	qs_publish "$tmp" "$QS_BASE_IMAGE" || return 1
	old="$(qs_old_images | tr '\n' ' ')"
	[ -z "$old" ] || echo "[quality-suite] Images of other suite versions are still on disk: ${old}(free the space: git actualizar-suite or bash ${QUALITY_SUITE_DIR}/install.sh)" >&2
}

# qs_publish_engine SOURCE FINGERPRINT PREVIOUS: qs_publish of the suite image, refused when the
# base no longer holds these inputs (another suite folder published its own meanwhile).
# Arguments: $1 temporary tag or base image; $2 fingerprint; $3 id of the suite image before.
# Returns: as qs_publish.
qs_publish_engine() {
	local rc=0
	qs_lock
	if qs_image_current "$QS_BASE_IMAGE" "$2"; then
		qs_publish "$1" "$QUALITY_SUITE_IMAGE" "$3" || rc=$?
	else
		rc=2
		case "$1" in *:tmp-*) docker image rm "$1" >/dev/null 2>&1 || true ;; esac
	fi
	qs_unlock
	return "$rc"
}

# qs_refresh_image FINGERPRINT: point the suite image at the current base, keeping installed tools.
# why: the tools sit above the engine layers, so the new engine is copied over them; rm first so
# deleted files do not linger. Past QS_MAX_LAYERS the tools are dropped and installed on demand.
# Arguments: $1 fingerprint of the base. Returns: 0 done, 2 the image changed meanwhile (call
# again), 1 docker failed. Errors: docker's messages.
qs_refresh_image() {
	local layers before tmp
	before="$(qs_image_id "$QUALITY_SUITE_IMAGE")"
	layers="$(qs_label "$QUALITY_SUITE_IMAGE" qs.layers)"
	layers="${layers:-0}"
	if [ -z "$(qs_label "$QUALITY_SUITE_IMAGE" qs.langs)" ] || [ "$layers" -ge "$QS_MAX_LAYERS" ]; then
		qs_publish_engine "$QS_BASE_IMAGE" "$1" "$before"
		return
	fi
	echo "[quality-suite] Updating the engine of ${QUALITY_SUITE_IMAGE} (installed tools are kept)..." >&2
	tmp="$(qs_tmp_tag)"
	printf 'FROM %s\nUSER root\nRUN rm -rf /opt/quality-suite\nCOPY --from=%s /opt/quality-suite /opt/quality-suite\nCOPY --from=%s /usr/local/bin/qs-install /usr/local/bin/qs-install\nUSER quality\n' \
		"$QUALITY_SUITE_IMAGE" "$QS_BASE_IMAGE" "$QS_BASE_IMAGE" |
		docker build ${QS_BUILD_OPTS[@]+"${QS_BUILD_OPTS[@]}"} -q -t "$tmp" \
			--label "qs.inputs=$1" --label "qs.layers=$((layers + 3))" - >/dev/null || return 1
	qs_publish_engine "$tmp" "$1" "$before"
}

# The image of this suite version exists and matches the suite; tools are added by qs_install_langs.
qs_ensure_image() {
	local fp rc
	fp="$(qs_fingerprint)"
	until qs_image_current "$QUALITY_SUITE_IMAGE" "$fp"; do
		qs_build_base "$fp" || return 1
		qs_image_current "$QUALITY_SUITE_IMAGE" "$fp" && return 0
		rc=0
		qs_refresh_image "$fp" || rc=$?
		case "$rc" in
		0) return 0 ;;
		2) ;;
		*) return 1 ;;
		esac
	done
}

# Read-only view of the repository's object store, for the previous version of each file.
# why: the encoding check tells new damage from damage already committed with 'git cat-file';
# a worktree's .git and the tree exported by pre-push are not usable inside the container
qs_git_opts() {
	local gd
	QS_GIT_OPTS=()
	gd="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
	QS_GIT_OPTS=(-v "$(qs_hostpath "$gd"):/qs-git:ro" -e QS_GIT_DIR=/qs-git)
}

# Common hardening for every analysis run: no network, read-only root, no capabilities.
qs_docker_opts() {
	QS_DOCKER_OPTS=(--rm --network none --read-only --tmpfs "/tmp:rw,exec,size=2g"
		--cap-drop ALL --security-opt no-new-privileges -e HOME=/tmp)
	if [ "$(uname -s)" = "Linux" ]; then
		# why: rootless Docker/Podman maps --user to a sub-uid that cannot write the bind mount
		if [ -z "${QS_ROOTLESS:-}" ]; then
			QS_ROOTLESS=0
			docker info -f '{{.SecurityOptions}}' 2>/dev/null | grep rootless >/dev/null && QS_ROOTLESS=1
			export QS_ROOTLESS
		fi
		[ "$QS_ROOTLESS" = "1" ] || QS_DOCKER_OPTS+=(--user "$(id -u):$(id -g)")
	fi
}

# Env file for docker: version knobs, parallel jobs and log settings from quality-suite.env (quotes stripped).
qs_env_file() {
	# why: on Windows the file must have a path docker.exe understands, so callers pass one
	# inside the repository's git dir (mktemp would give an MSYS /tmp path).
	local src="$1" out="${2:-$(mktemp)}"
	: >"$out"
	if [ -f "$src" ]; then
		grep -E '^(QUALITY_LEVEL|QUALITY_LOG_LEVEL|QUALITY_LOG_FORMAT|QUALITY_LOG_CONSOLE|QS_JOBS|[A-Z0-9_]*(VERSION|DIALECT|EDITION|_STD))=' "$src" |
			grep -v '^QUALITY_SUITE' | sed -E 's/^([A-Z0-9_]+)="(.*)"$/\1=\2/' >>"$out" || true
	fi
	local v
	for v in QUALITY_LEVEL QUALITY_LOG_LEVEL QUALITY_LOG_FORMAT QUALITY_LOG_CONSOLE QS_NO_PROMPT QS_JOBS; do
		[ -n "${!v:-}" ] && printf '%s=%s\n' "$v" "${!v}" >>"$out"
	done
	echo "$out"
}

# Run an engine command that edits files of a folder: version files, release notes, repository
# files. The folder is /workspace (writable); the git objects are mounted read-only.
#   qs_engine_tool <folder> <qs.py command> [arguments...]
qs_engine_tool() {
	local dir="$1"
	shift
	qs_ensure_image >&2 || return 1
	qs_docker_opts
	qs_git_opts
	docker run "${QS_DOCKER_OPTS[@]}" ${QS_GIT_OPTS[@]+"${QS_GIT_OPTS[@]}"} -e QS_PERSIST=0 \
		-e QS_REPO_NAME="$(basename "$(qs_repo_root)")" -e QUALITY_LOG_CONSOLE=ERROR \
		-v "$(qs_hostpath "$dir"):/workspace" -w /workspace -e QS_ROOT=/workspace "$QUALITY_SUITE_IMAGE" "$@"
}

# Run the engine read-only on a list file kept in the state dir: `langs` or `ask`.
#   qs_engine_query <langs|ask> <list-file>
qs_engine_query() {
	local what="$1" list="$2" root state
	root="$(qs_repo_root)"
	state="$(dirname "$list")"
	qs_docker_opts
	docker run "${QS_DOCKER_OPTS[@]}" -e "QS_FILES_FROM=/qs-state/$(basename "$list")" \
		-v "$(qs_hostpath "$root"):/workspace:ro" -v "$(qs_hostpath "$state"):/qs-state:ro" -w /workspace \
		"$QUALITY_SUITE_IMAGE" "$what" 2>/dev/null
}

# Add an image layer installing the missing languages (network only during this build).
# why: incremental layers keep earlier installs cached; past QS_MAX_LAYERS the image is
# rebuilt from the base in one layer (Docker caps layers at ~127). --progress=plain keeps
# the installer's messages visible; tools that failed are reported (and retried with
# QS_RETRY_FAILED=1) instead of blocking the commit.
# Arguments: the languages and tools. Returns: 0, or 1 when the build fails.
qs_install_langs() {
	local tries=0 rc
	while :; do
		tries=$((tries + 1))
		# why: after two builds lost to other publishers, build holding the lock so this one ends
		[ "$tries" != 3 ] || qs_lock
		rc=0
		qs_install_layer "$@" || rc=$?
		[ "$rc" = 2 ] || break
	done
	[ "$tries" -lt 3 ] || qs_unlock
	return "$rc"
}

# qs_install_layer LANG...: one try of qs_install_langs: build the layer on the current image and
# publish it. Arguments: the languages and tools. Returns: 0 done or nothing missing, 1 the build
# failed, 2 the image changed while building (try again).
qs_install_layer() {
	local have want layers from all nc=() t todo=() before tmp rc=0
	before="$(qs_image_id "$QUALITY_SUITE_IMAGE")"
	have="$(qs_label "$QUALITY_SUITE_IMAGE" qs.langs)"
	# why: another repository may have installed some of them meanwhile
	for t in "$@"; do
		case " $have " in *" $t "*) [ "${QS_RETRY_FAILED:-0}" = 1 ] && todo+=("$t") ;; *) todo+=("$t") ;; esac
	done
	[ "${#todo[@]}" -gt 0 ] || return 0
	set -- "${todo[@]}"
	layers="$(qs_label "$QUALITY_SUITE_IMAGE" qs.layers)"
	layers="${layers:-0}"
	# shellcheck disable=SC2086 # why: $have is a space-separated list of tools, split on purpose
	all="$(printf '%s\n' $have "$@" | awk 'NF && !seen[$0]++' | tr '\n' ' ' | sed 's/ $//')"
	from="$QUALITY_SUITE_IMAGE"
	want="$*"
	if [ "$layers" -ge "$QS_MAX_LAYERS" ]; then
		from="$QS_BASE_IMAGE"
		want="$all"
		layers=0
		echo "[quality-suite] Compacting the image (${QS_MAX_LAYERS} layers reached)..." >&2
	fi
	[ "${QS_REBUILD:-0}" = "1" ] && nc=(--no-cache)
	echo "[quality-suite] Installing tools for: ${*} (one-time, needs network)..." >&2
	local log="$QS_HOME/install.log"
	mkdir -p "$QS_HOME"
	tmp="$(qs_tmp_tag)"
	printf 'FROM %s\nUSER root\nRUN qs-install %s\nUSER quality\n' "$from" "$want" |
		docker build ${nc[@]+"${nc[@]}"} ${QS_BUILD_OPTS[@]+"${QS_BUILD_OPTS[@]}"} --progress=plain -t "$tmp" \
			--label "qs.langs=${all}" --label "qs.layers=$((layers + 1))" - 2>&1 |
		tee "$log.$$" | grep -E '\[qs-install\] (WARN|ERROR|INFO installed)' >&2 || true
	mv -f "$log.$$" "$log"
	# why: a failed build keeps the previous image; say so instead of retrying silently every commit
	if [ -z "$(qs_image_id "$tmp")" ]; then
		echo "[quality-suite] ERROR: the tools for '${*}' could not be added to the image; built-in checks run" \
			"meanwhile and the next commit retries. Full log: $log" >&2
		grep -vE '^#[0-9]+ (sha256|extracting|DONE|CACHED|\[internal\])' "$log" | tail -n 8 | sed 's/^/    /' >&2
		return 1
	fi
	qs_publish "$tmp" "$QUALITY_SUITE_IMAGE" "$before" || rc=$?
	[ "$rc" = 0 ] || return "$rc"
	local failed
	failed="$(docker run --rm --entrypoint sh "$QUALITY_SUITE_IMAGE" -c \
		'ls /opt/qs/state 2>/dev/null | sed -n "s/^failed\.//p"' 2>/dev/null | tr '\n' ' ')"
	if [ -n "$failed" ]; then
		echo "[quality-suite] WARN: not installed: ${failed}(built-in checks cover them; retry: QS_RETRY_FAILED=1 git commit)" >&2
	fi
}

# file:// URI of the JSON Schema on the host, so editors validate .quality-rules.json.
qs_schema_uri() {
	local p="${QUALITY_SUITE_DIR}/schema/quality-rules.schema.json"
	if command -v cygpath >/dev/null 2>&1; then echo "file:///$(cygpath -m "$p")"; else echo "file://$p"; fi
}
