#!/usr/bin/env bash
# tags-trace.sh - part "trace" of the flow check "tags" (TC2): a version absorbed into a combined
# release keeps its own tag and its changelog section. Sourced by scripts/ci-flow-check.sh, which
# runs fc_tags_trace after fc_tags. Needs flow-check-lib.sh and tags.sh (fc_tags_regex).
# Env: QS_FC_WEEKLY=1 (set by the weekly full-history run): scan every commit of the ref and print
# the gaps as uncounted notices. Otherwise only the commits of the pushed range are checked and a
# gap is a finding. The result never depends on the date.

# fc_trace_sections COMMIT: print the versions that have a '## <v>' or '## [<v>]' heading in CHANGELOG.md.
# Arguments: $1 a commit (or empty). Return value: 0, one version per line (maybe none).
fc_trace_sections() {
	[ -n "${1:-}" ] || return 0
	git show "$1:CHANGELOG.md" 2>/dev/null |
		sed -nE 's/^## \[?([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?)\]?( .*)?$/\1/p'
	return 0
}

# fc_trace_tags REMOTE: print the tags of the remote, "<name> annotated|lightweight" per line.
# Arguments: $1 remote name. Reads it with ls-remote; with no reachable remote, the local tags.
# Return value: 0.
fc_trace_tags() {
	local out
	if out="$(git ls-remote --tags "${1:-origin}" 2>/dev/null)" && [ -n "$out" ]; then
		printf '%s\n' "$out" | awk '{n=$2; sub("^refs/tags/","",n); if (n ~ /\^\{\}$/) {sub(/\^\{\}$/,"",n); a[n]=1} else s[n]=1}
			END {for (n in s) print n, (n in a) ? "annotated" : "lightweight"}'
	else
		git for-each-ref --format='%(refname:strip=2) %(objecttype)' refs/tags |
			sed 's/ tag$/ annotated/; s/ commit$/ lightweight/'
	fi
	return 0
}

# fc_trace_report CHECK SUBJECT PROBLEM FIX: report a gap of a combine.
# Arguments: as fc_finding. Output: a finding, or in the weekly run an uncounted fc_notice
# ("PROBLEM; fix: FIX"). Return value: 0.
fc_trace_report() {
	if fc_weekly; then
		fc_notice "$1" "$2" "$3; fix: $4"
	else
		fc_finding "$1" "$2" "$3" "$4"
	fi
	return 0
}

# fc_trace_recreate VERSION COMMIT: print the commands that put the lost annotated tag of VERSION back.
# They are only printed: the check never writes a tag.
# Arguments: $1 the version, $2 the commit the tag belongs on. Return value: 0.
fc_trace_recreate() {
	local name="${QS_BR_TAG:-$FC_TAGS_DEFAULT}"
	name="${name//\{version\}/$1}"
	case "$name" in *"{"*) name="$1" ;; esac # why: the {ot} or {date} of a lost name is unknown
	printf "git tag -a -m 'Release %s' %s %s && git push origin refs/tags/%s" "$1" "$name" "$2" "$name"
}

# fc_trace_check COMMIT VERSION TAGS AFTER SHA: check one absorbed version of a combine.
# Arguments: $1 the combine commit, $2 the version, $3 the fc_trace_tags listing, $4 the tip whose
# CHANGELOG.md is read, $5 the commit the tag of the version belongs on. Output: a finding (a notice in the weekly run) per missing or lightweight
# tag and per missing section. Return value: 0.
fc_trace_check() {
	local c="$1" v="$2" tags="$3" after="$4" sha="$5" line tag="" kind="" re
	re="^v?${v//./\\.}(-.*)?$"
	while read -r line; do
		[ -n "$line" ] || continue
		printf '%s' "${line% *}" | grep -Eq "$re" || continue
		tag="${line% *}" kind="${line##* }"
		break
	done <<<"$tags"
	if [ -z "$tag" ]; then
		fc_trace_report tags "$v" "version $v was combined by ${c:0:10} but has no tag on the remote" \
			"recreate it: $(fc_trace_recreate "$v" "$sha")"
	elif [ "$kind" != annotated ]; then
		fc_trace_report tags "$tag" "tag of combined version $v is lightweight" "recreate it with git tag -a"
	fi
	fc_trace_sections "$after" | grep -Fxq "$v" ||
		fc_trace_report tags "$v" "CHANGELOG.md has no '## $v' section although it was combined" \
			"keep the section of every combined version"
	return 0
}

# fc_trace_removed COMMIT TAGS: report a published version whose changelog section a commit removed.
# Arguments: $1 the commit (its first parent is compared), $2 the fc_trace_tags listing. Output: a
# finding per removed section whose version has a tag. Return value: 0.
fc_trace_removed() {
	local c="$1" tags="$2" p v
	p="$(git rev-parse -q --verify "$c^" 2>/dev/null)" || return 0
	while read -r v; do
		[ -n "$v" ] || continue
		fc_trace_sections "$c" | grep -Fxq "$v" && continue
		printf '%s\n' "$tags" | cut -d' ' -f1 | grep -Eq "^v?${v//./\\.}(-.*)?$" || continue
		fc_trace_report tags "${c:0:10}" "removed the published '## $v' section of CHANGELOG.md" \
			"restore the section (a released version keeps its changelog entry)"
	done < <(fc_trace_sections "$p")
	return 0
}

# fc_tags_trace REF BEFORE AFTER REMOTE: CI entry of TC2 (traceability of combined versions).
# Arguments: as ci-flow-check.sh. Only branch refs are judged. Every pushed commit with
# 'Squashes: <v>/RELEASE <sha>' lines names absorbed versions; each keeps an annotated tag on the
# remote and its section in CHANGELOG.md at AFTER, and so does the version of a '<v>/RELEASE' tip.
# Any pushed commit that drops the section of a tagged version is reported. Return value: 0.
fc_tags_trace() {
	local ref="$1" before="${2:-}" after="${3:-}" remote="${4:-origin}" c tags v vs own sq
	local -a list=(fc_commits "$before" "$after" "$remote")
	case "$ref" in refs/heads/*) ;; *) return 0 ;; esac
	[ -n "${after//0/}" ] || return 0
	! fc_weekly || list=(fc_unlinked "$after") # why: weekly scans all history
	tags="$(fc_trace_tags "$remote")"
	while read -r c; do
		[ -n "$c" ] || continue
		fc_trace_removed "$c" "$tags"
		sq="$(git show -s --format=%B "$c" |
			sed -nE 's#^Squashes: ([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?)/[^ ]* ([0-9a-f]{40})[[:space:]]*$#\1 \3#p')"
		vs="$(cut -d' ' -f1 <<<"$sq" | sort -u)"
		[ -n "$vs" ] || continue
		# why: the last line of a version is the newest RELEASE tip that was squashed
		while read -r v; do
			fc_trace_check "$c" "$v" "$tags" "$after" "$(awk -v v="$v" '$1 == v { s = $2 } END { print s }' <<<"$sq")"
		done <<<"$vs"
		own="$(git show "$after:VERSION" 2>/dev/null | tr -d '[:space:]')"
		# why: a version also named by a Squashes line was already judged, with its own tip
		case "$ref" in */RELEASE) [ -z "$own" ] || grep -qxF "$own" <<<"$vs" || fc_trace_check "$c" "$own" "$tags" "$after" "$after" ;; esac
	done < <("${list[@]}")
	return 0
}
