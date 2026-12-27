#!/usr/bin/env bash
# to-markdown.sh - turn documents into Markdown with a local converter that has no network.
#   to-markdown.sh [--out DIR] [--force] [--] FILE...
# Each FILE (PDF, docx, pptx, xlsx, html, csv, txt) gives <FILE>.md beside it, or in DIR. An
# existing file is replaced only with --force. The documents are not trusted: the container has no
# network, no access to the disk (the document goes in by stdin, the text comes out by stdout), no
# privileges, and limits of memory and time. Its image (converter/) is built on the first use.
# Env: QS_CONVERT_MEMORY (default 1g), QS_CONVERT_SECONDS (default 120), QS_BUILD_NETWORK.
# Exit: 0 every file converted (losses are printed), 1 some file was not, 2 wrong usage.
set -euo pipefail
QUALITY_SUITE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/qs-docker-lib.sh
. "${QUALITY_SUITE_DIR}/scripts/qs-docker-lib.sh"

# usage: print how to call the script and stop.
# Arguments: none. Returns: never (exit 2).
usage() {
	echo "usage: to-markdown.sh [--out DIR] [--force] [--] FILE..." >&2
	exit 2
}

# say: print a message of the script on stderr.
# Arguments: $@ the message. Returns: 0.
say() { echo "[to-markdown] $*" >&2; }

# converter_image: print the image of the converter, building it when missing. The tag is the
# content of converter/, so a change of the suite gives a new image.
# Arguments: none. Returns: 0; 1 when the build fails. Errors: those of docker on stderr.
converter_image() {
	local dir="${QUALITY_SUITE_DIR}/converter" image id
	id="$(cat "$dir/Dockerfile" "$dir/requirements.txt" "$dir/convert.py" | git hash-object --no-filters --stdin)"
	image="qs-convert:${id:0:12}"
	if ! docker image inspect "$image" >/dev/null 2>&1; then
		say "building ${image} (first use, needs network)..."
		docker build ${QS_BUILD_OPTS[@]+"${QS_BUILD_OPTS[@]}"} -q -t "$image" "$(qs_hostpath "$dir")" >/dev/null || return 1
	fi
	echo "$image"
}

# run_converter: convert one document inside the container.
# Arguments: $1 image; $2 extension; stdin the document. Returns: 0 converted, 1 refused, 124/137
# out of time or memory; other: docker failed. Output: the Markdown; messages on stderr.
run_converter() {
	local memory="${QS_CONVERT_MEMORY:-1g}"
	# why no mount and no logs: the container sees nothing of the host and keeps no copy of the text
	docker run --rm -i --init --network none --read-only --tmpfs /tmp:rw,size=64m \
		--cap-drop ALL --security-opt no-new-privileges --user 65534:65534 --log-driver none \
		--memory "$memory" --memory-swap "$memory" --cpus 2 --pids-limit 64 \
		"$1" "${QS_CONVERT_SECONDS:-120}" "$2"
}

# convert_file: convert one file and write its Markdown.
# Arguments: $1 image; $2 the file; $3 the destination. Returns: 0 written, 1 not (reason on stderr).
convert_file() {
	local image="$1" file="$2" dest="$3" ext rc=0
	if [ ! -f "$file" ]; then
		say "$file: no such file"
		return 1
	fi
	ext="${file##*.}"
	ext="$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')"
	if [ -d "$dest" ] || { [ "$FORCE" != 1 ] && { [ -e "$dest" ] || [ -L "$dest" ]; }; }; then
		say "$dest: already exists (--force replaces it)"
		return 1
	fi
	# why: written beside the destination and moved, so a failure leaves no half file
	TMP="$(mktemp "$(dirname -- "$dest")/.to-markdown.XXXXXX")" || return 1
	run_converter "$image" "$ext" <"$file" >"$TMP" || rc=$?
	if [ "$rc" != 0 ]; then
		case "$rc" in
		124 | 137) say "$file: stopped, it needs more time or memory than the limit" ;;
		*) say "$file: not converted" ;;
		esac
		rm -f -- "$TMP"
		return 1
	fi
	# why: mktemp makes the file readable by its owner alone
	chmod 644 "$TMP"
	mv -f -- "$TMP" "$dest"
	say "$file -> $dest"
}

OUT="" FORCE=0 TMP=""
while [ $# -gt 0 ]; do
	case "$1" in
	--out)
		[ $# -gt 1 ] || usage
		OUT="$2"
		shift 2
		;;
	--force)
		FORCE=1
		shift
		;;
	--)
		shift
		break
		;;
	-*) usage ;;
	*) break ;;
	esac
done
[ $# -gt 0 ] || usage
qs_docker_ready || {
	say "Docker is not running"
	exit 1
}
[ -z "$OUT" ] || mkdir -p -- "$OUT"
image="$(converter_image)" || {
	say "the converter image could not be built"
	exit 1
}
trap '[ -z "$TMP" ] || rm -f -- "$TMP"' EXIT
status=0 written=$'\n'
for file in "$@"; do
	name="$(basename -- "$file")"
	dest="${OUT:-$(dirname -- "$file")}/${name}.md"
	# why: two files of the same name into one --out folder must not replace each other, even forced
	case "$written" in *$'\n'"$dest"$'\n'*)
		say "$file: $dest was already written by this run"
		status=1
		continue
		;;
	esac
	if convert_file "$image" "$file" "$dest"; then written="$written$dest"$'\n'; else status=1; fi
done
exit "$status"
