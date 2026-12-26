#!/usr/bin/env bash
# install.sh - build the base image (tagged by VERSION) and install the hooks into the
# target repo. Language tools are installed later, on demand, by the first commit that
# needs them, into ONE image shared by every repository on this machine. The repo gets thin
# hook wrappers that run the hooks of the suite folder, so updating the suite updates every
# repository (scripts/qs-update.sh). Idempotent via quality-suite.env: QUALITY_SUITE_DIR is
# always refreshed; user parameters (versions, heavy command) are kept.
#   QUALITY_LANGS="java python" ./install.sh   pre-installs those languages now (optional)
#   QS_REPO_FILES=0 ./install.sh               do not create the missing standard repository files
#   QS_SHARED=0 ./install.sh                   do not build the shared AI config home (~/.code-quality-suite/shared)
#   QS_DEV_SUITE=1 ./install.sh (or --dev)     point the repo at this working checkout, not a pinned copy
#   Usage: ./install.sh [--dev] [repo-path]
set -euo pipefail

DEV="${QS_DEV_SUITE:-0}"
if [ "${1:-}" = "--dev" ]; then
	DEV=1
	shift
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="$(cat "${SCRIPT_DIR}/VERSION" 2>/dev/null || echo latest)"
IMAGE="${QUALITY_SUITE_IMAGE:-code-quality-suite:${VERSION}}"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/scripts/require-bash.sh"
qs_require_bash || exit 1

# QS_SKIP_IMAGE=1: hooks only (qs-update.sh re-points repositories without building anything)
if [ "${QS_SKIP_IMAGE:-0}" != 1 ]; then
	echo "[install] Building ${IMAGE} (base: engine + installer)..."
	# why: the hooks are installed even if the build fails now (Docker stopped, no network): the
	# first commit builds the image, and blocks with the reason if it still cannot
	# shellcheck disable=SC2086 # why: QUALITY_LANGS is a space separated list of language ids
	"${SCRIPT_DIR}/scripts/build-image.sh" "${SCRIPT_DIR}" "${IMAGE}" ${QUALITY_LANGS:-} ||
		echo "[install] WARN: the image could not be built now; the first commit will build it." >&2
fi

TARGET_REPO="${1:-$(pwd)}"
cd "${TARGET_REPO}"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
	{
		echo "[install] ERROR: '${TARGET_REPO}' is not a git repo." >&2
		exit 1
	}

# why: core.hooksPath (Husky, corporate setups) and linked worktrees move the hooks directory
if [ -n "$(git config --get core.hooksPath || true)" ] && [ "${QS_FORCE_HOOKS:-0}" != "1" ]; then
	echo "[install] core.hooksPath is set to '$(git config --get core.hooksPath)'; another tool manages hooks." >&2
	echo "          Re-run with QS_FORCE_HOOKS=1 to install there anyway, or call our hooks from that tool." >&2
	exit 1
fi
HOOK_DIR="$(git rev-parse --path-format=absolute --git-path hooks 2>/dev/null || echo "$(git rev-parse --absolute-git-dir)/hooks")"
mkdir -p "${HOOK_DIR}"
ENV_FILE="${HOOK_DIR}/quality-suite.env"
# shellcheck source=scripts/qs-common.sh
. "${SCRIPT_DIR}/scripts/qs-common.sh" # qs_link / qs_unlink

# Hooks: ONE copy per machine in $QS_HOME/hooks (default ~/.config/code-quality-suite/hooks; on
# Windows %USERPROFILE%\.config\code-quality-suite\hooks) and, in each repository, symbolic links
# to it. The common hooks run the hook of the suite folder named in the repository's
# quality-suite.env, so updating the suite updates every repository. Where symbolic links cannot
# be created (Windows without Developer Mode) or QS_HOOK_LINKS=0, the repository gets a one-line
# stub that runs the common hook instead. When the suite is missing, the checks block.
QS_HOME="${QS_HOME:-${HOME:-/tmp}/.config/code-quality-suite}"
COMMON="$QS_HOME/hooks"
# Materialise the release of this suite checkout into a per-version folder under QS_HOME, once
# per version, so that switching branches in the checkout never changes what other repos run.
# Arguments: none (reads SCRIPT_DIR, VERSION, QS_HOME, DEV). Return value: prints the folder the
# repos must use (a pinned copy; SCRIPT_DIR itself when it is no git checkout, is already a pinned
# copy or dev mode is on). Errors: status 1 for a dirty tree without a release tag, or when the
# copy cannot be made.
pin_suite() {
	local top ref label dest tmp dirty=0
	[ "$DEV" != 1 ] || {
		printf '%s' "$SCRIPT_DIR"
		return 0
	}
	top="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
	# why -ef: git prints the resolved path (/private/tmp, C:/...), so the texts may differ
	[ -n "$top" ] && [ "$top" -ef "$SCRIPT_DIR" ] || {
		printf '%s' "$SCRIPT_DIR"
		return 0
	}
	[ -z "$(git -C "$SCRIPT_DIR" status --porcelain --untracked-files=no 2>/dev/null)" ] || dirty=1
	if git -C "$SCRIPT_DIR" rev-parse -q --verify "refs/tags/$VERSION^{commit}" >/dev/null; then
		ref="$VERSION" label="$VERSION"
		[ "$dirty" = 0 ] || echo "[install] WARN: the suite tree is dirty; the pinned copy is the tag $VERSION." >&2
	else
		[ "$dirty" = 0 ] || {
			echo "[install] ERROR: no tag $VERSION and the suite tree is dirty; commit it or use --dev." >&2
			return 1
		}
		ref="HEAD" label="$VERSION-$(git -C "$SCRIPT_DIR" rev-parse --short HEAD)"
		echo "[install] WARN: no tag $VERSION; pinning the commit $label." >&2
	fi
	dest="$QS_HOME/suite/$label"
	if [ ! -f "$dest/VERSION" ]; then
		tmp="$dest.tmp.$$"
		rm -rf "$tmp"
		mkdir -p "$tmp"
		if git -C "$SCRIPT_DIR" archive "$ref" | tar -x -C "$tmp"; then
			rm -rf "$dest"
			mv "$tmp" "$dest"
		else
			rm -rf "$tmp"
			echo "[install] ERROR: cannot pin the suite at $dest" >&2
			return 1
		fi
	fi
	printf '%s' "$dest"
}
SUITE_PIN="$(pin_suite)" || exit 1

# Shared home: ONE folder per machine (~/.code-quality-suite/shared) with the AI/agent files of
# this suite (skills, subagents), read-only, built from the pinned copy; the latest install wins.
# QS_SHARED=0 skips it. A failure only warns: repositories keep working with their own copies.
if [ "${QS_SHARED:-1}" != 0 ]; then
	# shellcheck source=scripts/qs-shared.sh
	. "$SCRIPT_DIR/scripts/qs-shared.sh"
	qs_shared_build "$SUITE_PIN" "$VERSION" ||
		echo "[install] WARN: the shared home $(qs_shared_home) could not be built." >&2
	# old unedited copies in the installed repositories become links again (or fresh copies)
	qs_shared_refresh_all
fi

mkdir -p "$COMMON"
write_common() { # $1 = hook name, $2 = exit code when the suite is missing
	cat >"$COMMON/$1.tmp.$$" <<EOF
#!/usr/bin/env bash
# code-quality-suite common hook ($1): every repository's .git/hooks/$1 links here. Runs the
# hook of the suite folder named in that repository's quality-suite.env. Written by install.sh.
HOOK_DIR="\$(git rev-parse --path-format=absolute --git-path hooks 2>/dev/null || true)"
[ -n "\$HOOK_DIR" ] || HOOK_DIR="\$(cd "\$(dirname "\$0")" && pwd)"
SUITE="\$(sed -n 's/^QUALITY_SUITE_DIR="\\(.*\\)"\$/\\1/p' "\$HOOK_DIR/quality-suite.env" 2>/dev/null | head -n1)"
if [ ! -f "\$SUITE/hooks/$1" ]; then
  echo "[quality-suite] $1: the suite is not at '\${SUITE:-?}' (moved or deleted)." >&2
  echo "                Re-point this repository: bash <suite folder>/install.sh \"\$(git rev-parse --show-toplevel 2>/dev/null)\"" >&2
  exit $2
fi
QS_HOOK_DIR="\$HOOK_DIR" exec bash "\$SUITE/hooks/$1" "\$@"
EOF
	chmod +x "$COMMON/$1.tmp.$$"
	mv -f "$COMMON/$1.tmp.$$" "$COMMON/$1" # why mv: a hook running right now keeps its old file
}
link_hook() { # $1 = hook name: .git/hooks/<name> -> $COMMON/<name>
	local target="$COMMON/$1" link="${HOOK_DIR}/$1" made=0
	qs_unlink "$link"
	# why symlink only: a copied hook would go stale; the stub below always runs the current one
	if [ "${QS_HOOK_LINKS:-1}" != 0 ] && QS_LINK_MODE=symlink qs_link "$target" "$link"; then made=1; fi
	if [ "$made" = 0 ]; then
		printf '#!/usr/bin/env bash\n# code-quality-suite hook stub (no symbolic link here): runs the common hook\nexec "%s" "$@"\n' \
			"$target" >"$link"
		chmod +x "$link"
		HOOK_STUBS=1
	fi
}
HOOK_STUBS=0
for h in pre-commit pre-push prepare-commit-msg commit-msg pre-rebase pre-merge-commit post-checkout post-commit reference-transaction; do
	case "$h" in prepare-commit-msg | post-checkout | post-commit | reference-transaction) write_common "$h" 0 ;; *) write_common "$h" 1 ;; esac
	# why: keep a hook that is not ours (e.g. Gerrit's Change-Id commit-msg) instead of overwriting it
	if [ -e "${HOOK_DIR}/$h" ] || [ -L "${HOOK_DIR}/$h" ]; then
		if ! { readlink "${HOOK_DIR}/$h" 2>/dev/null | grep 'code-quality-suite' >/dev/null; } &&
			! grep -q 'code-quality-suite' "${HOOK_DIR}/$h" 2>/dev/null; then
			mv "${HOOK_DIR}/$h" "${HOOK_DIR}/$h.pre-cqs"
			echo "[install] existing $h hook kept as $h.pre-cqs (not chained)" >&2
		fi
	fi
	link_hook "$h"
done

# Repo-local git config + aliases for the branch/merge model (idempotent).
. "${SCRIPT_DIR}/scripts/git-flow-lib.sh"
configure_repo "${SUITE_PIN}"

env_set() {
	local k="$1" v="$2"
	if [ -f "$ENV_FILE" ] && grep -q "^$k=" "$ENV_FILE"; then
		sed -i.bak "s|^$k=.*|$k=\"$v\"|" "$ENV_FILE" && rm -f "$ENV_FILE.bak"
	else printf '%s="%s"\n' "$k" "$v" >>"$ENV_FILE"; fi
}

touch "$ENV_FILE"
# Derived keys: always current.
env_set QUALITY_SUITE_DIR "$SUITE_PIN"
# why: the image name follows the suite VERSION at run time (one shared image per version);
# store it only when the caller asked for a custom image explicitly
if [ -n "${QUALITY_SUITE_IMAGE:-}" ]; then
	env_set QUALITY_SUITE_IMAGE "$IMAGE"
else sed -i.bak '/^QUALITY_SUITE_IMAGE=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak"; fi
sed -i.bak '/^QUALITY_LANGS=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak" # why: v1 key; the image label tracks it now
# why: versions are pinned in .quality-rules.json; legacy keys here (PMD_JAVA_VERSION...) still seed it.
grep -q "QUALITY_HEAVY_CMD" "$ENV_FILE" || printf '# QUALITY_HEAVY_CMD="mvn -B verify"\n' >>"$ENV_FILE"
# why: commit and branch policies live in .quality-rules.json ("commit", "branches") since 2.1
sed -i.bak -E '/^COMMIT_(SUBJECT_MAX|TYPES)=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak"

# why: the rules file is personal to each clone; ignore it locally without touching .gitignore.
EXCL="$(git rev-parse --git-path info/exclude)"
mkdir -p "$(dirname "$EXCL")"
grep -qx '/.quality-rules.json' "$EXCL" 2>/dev/null || echo '/.quality-rules.json' >>"$EXCL"
mkdir -p "$(git rev-parse --absolute-git-dir)/quality-suite"

# why: scripts/qs-update.sh re-points every repository installed on this machine
touch "$QS_HOME/repos.list"
REPO_TOP="$(cd "$(git rev-parse --show-toplevel)" && pwd)"
grep -qxF "$REPO_TOP" "$QS_HOME/repos.list" || printf '%s\n' "$REPO_TOP" >>"$QS_HOME/repos.list"
# why: one-time migration of an existing rules file (branches.model 5); the engine does it
# in Docker on the next commit, this applies it now for `git instalar` / `git actualizar-suite`
# why: the Windows Store python3 stub exists on Git Bash but fails, so try each until one works
# why: rules-upgrade also writes the suite stamp (<git common dir>/quality-suite/suite-version)
# (git actualizar-suite runs it itself afterwards, to show the changes: QS_SKIP_RULES_UPGRADE=1)
_up_out="$(mktemp)"
# why: a native Windows python cannot open /c/... paths (Git Bash); cygpath -m gives C:/...
# Arguments: $1 path. Returns: 0 and the path in the form python reads.
_native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
if [ "${QS_SKIP_RULES_UPGRADE:-0}" != 1 ]; then
	_migrated=0
	# why: qs_python (scripts/qs-common.sh) picks the python; without the suite files the same
	# search (python3, python, py; Python 3 only) runs locally
	if [ -f "$SCRIPT_DIR/scripts/qs-common.sh" ]; then
		# shellcheck disable=SC1091
		. "$SCRIPT_DIR/scripts/qs-common.sh"
		_py="$(qs_python || true)"
	else
		_py=""
		for _c in python3 python py; do
			if command -v "$_c" >/dev/null 2>&1 && "$_c" -c 'import sys; sys.exit(sys.version_info[0] != 3)' >/dev/null 2>&1; then
				_py="$_c"
				break
			fi
		done
	fi
	if [ -n "$_py" ] && "$_py" "$(_native "$SCRIPT_DIR/engine/policy.py")" rules-upgrade "$(_native "$REPO_TOP")" >"$_up_out"; then
		_migrated=1
	fi
	[ "$_migrated" = 1 ] || echo "[install] WARN: no working python3/python: rules file not upgraded (the engine does it on the next commit)" >&2
	# the change lines (added ... / migrated ...), as migrate printed them
	grep -E '^(added|migrated) ' "$_up_out" | sed 's/^/[quality-suite] .quality-rules.json: /' || true
fi
rm -f "$_up_out"

echo "[install] Hooks: pre-commit, pre-push, prepare-commit-msg, commit-msg, pre-rebase, pre-merge-commit,"
echo "          post-checkout, post-commit -> $([ "$HOOK_STUBS" = 1 ] && echo "stubs running" || echo "symbolic links to") ${COMMON}"
echo "[install] Rules file: .quality-rules.json (created on the first commit; schema: ${SCRIPT_DIR}/schema/)"
echo "[install] Branch commands (git aliases): git np | nr | convertir-padre | subir | integra | arbol | estructura (es) | changelog | release | publicar | promover"
echo "[install] Other aliases: git amend | git encoding [--fix] | git repo-files"
echo "[install] Config: ${ENV_FILE}"
echo "[install] Image:  ${IMAGE} (one image per suite version, shared by every repository)"

# Standard repository files (README, CHANGELOG, VERSION, CONTRIBUTING... DEVELOPMENT): the missing
# ones are created from the git history and pom.xml, never overwritten, and left for you to review
# and commit. Not during updates (QS_SKIP_IMAGE=1) or with QS_REPO_FILES=0.
if [ "${QS_SKIP_IMAGE:-0}" != 1 ] && [ "${QS_REPO_FILES:-1}" != 0 ]; then
	echo "[install] Repository files (missing ones only; review and commit them):"
	if out="$(bash "${SCRIPT_DIR}/scripts/git-rama.sh" repo-files 2>&1)"; then
		printf '%s\n' "$out" | grep -v ' exists: ' || echo "  (all present)"
	else
		echo "[install] WARN: repository files not created now ($(printf '%s' "$out" | tail -n1)); later: git repo-files" >&2
	fi
fi
