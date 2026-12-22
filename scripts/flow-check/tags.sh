#!/usr/bin/env bash
# tags.sh - flow check "tags": release tag rules (TC1) and the hook for the tags-*.sh parts.
# Sourced by scripts/ci-flow-check.sh (fc_tags) and by the pre-push stage (fc_tags_local).
# Parts: tags-<name>.sh files define fc_tags_<name> (CI, run by ci-flow-check.sh) and
# fc_tags_<name>_local (pre-push, run by the stage, which loads every flow-check file).
# Needs scripts/flow-check-lib.sh (fc_finding). Template of the tag name: QS_BR_TAG ('{version}').
FC_TAGS_DEFAULT='{version}'

# fc_tags_regex: print the extended regex a release tag name must match (from QS_BR_TAG).
# Arguments: none. Return value: 0, the anchored regex on stdout.
fc_tags_regex() {
	declare -F qs_policy_load >/dev/null && qs_policy_load 2>/dev/null
	local t="${QS_BR_TAG:-$FC_TAGS_DEFAULT}"
	local rv='[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?' ro='[0-9A-Za-z_.-]+' rd='[0-9]{8}'
	t="${t//./\\.}"
	t="${t//\{version\}/$rv}"
	t="${t//\{ot\}/$ro}"
	t="${t//\{date\}/$rd}"
	printf '^v?%s$' "$t" # why: git release <tag> may name it vX.Y.Z by hand
}

# fc_tags_rel_check REF AFTER: report what is wrong with one release tag (TC1).
# Arguments: $1 the tag ref (refs/tags/<name> or <name>), $2 the tag object sha (empty: read the ref).
# Output: one fc_finding per problem (lightweight, name off branches.tag, VERSION, CHANGELOG
# section, README badge). Return value: 0. Refs under ot/ and non-tag refs are ignored here.
fc_tags_rel_check() {
	local ref="$1" after="${2:-}" name obj commit ver want
	case "$ref" in
	refs/tags/*) name="${ref#refs/tags/}" ;;
	refs/*) return 0 ;;
	*) name="$ref" ;;
	esac
	case "$name" in ot/*) return 0 ;; esac
	[ -n "${after//0/}" ] || after="$(git rev-parse -q --verify "refs/tags/$name" 2>/dev/null)" || return 0
	obj="$(git cat-file -t "$after" 2>/dev/null)" || return 0
	[ "$obj" = tag ] || fc_finding tags "$name" "release tag is lightweight" \
		"recreate it with git tag -a $name -m <notes> (git publicar does)"
	if ! printf '%s' "$name" | grep -Eq "$(fc_tags_regex)"; then
		fc_finding tags "$name" "tag name does not match branches.tag '${QS_BR_TAG:-$FC_TAGS_DEFAULT}'" \
			"name it after the template"
		return 0
	fi
	commit="$(git rev-parse -q --verify "$after^{commit}" 2>/dev/null)" || return 0
	ver="$(printf '%s' "$name" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?' | head -n 1)"
	want="$(git show "$commit:VERSION" 2>/dev/null | tr -d '[:space:]')"
	case "${name#v}" in "$want" | "$want"-*) ver="$want" ;; esac # why: {ot} templates append a suffix
	[ "$want" = "$ver" ] || fc_finding tags "$name" "VERSION is '$want', the tag says '$ver'" \
		"the tagged commit must carry VERSION $ver"
	git show "$commit:CHANGELOG.md" 2>/dev/null | grep -E "^## \[?(${name//./\\.}|${ver//./\\.})\]?( |$)" >/dev/null ||
		fc_finding tags "$name" "CHANGELOG.md has no '## $name' section" "write it on <version>/RELEASE"
	git show "$commit:README.md" 2>/dev/null | grep -F 'qs:version' | grep -F -e "$ver" -e "${ver//-/--}" >/dev/null ||
		fc_finding tags "$name" "README badge does not show $ver" "git release rewrites it"
	return 0
}

# fc_tags REF BEFORE AFTER REMOTE: CI entry of the check; reports the TC1 problems of a pushed tag.
# Arguments: as ci-flow-check.sh. Return value: 0 (findings are counted by fc_finding).
fc_tags() {
	fc_tags_rel_check "$1" "${3:-}"
}

# fc_tags_local REF OLD NEW: pre-push entry of TC1 (the stage runs the parts' own _local entries).
# Arguments: $1 ref being pushed, $2 old sha, $3 new sha. Output: findings through fc_finding.
# Return value: 0 (the caller reads FC_FINDINGS).
fc_tags_local() {
	fc_tags_rel_check "$1" "${3:-}"
}
