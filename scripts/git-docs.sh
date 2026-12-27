#!/usr/bin/env bash
# git-docs.sh - the changelog writer of the DOCS branch (git changelog --escribir) and what
# git release shares with it: the reviewed text and the sections of tags published apart.
# Sourced by rama/release.sh; defines functions only.
# why: set -euo pipefail and the variables shared between modules come from git-rama.sh
# shellcheck disable=SC2034,SC2154

# docs_undated: copy stdin without the date of the '## <version>' heading of REL_VERSION.
# Arguments: none; reads REL_VERSION. Returns: 0.
docs_undated() {
	tr -d '\r' | awk -v v="$REL_VERSION" '
		index($0, "## [" v "] - ") == 1 { $0 = "## [" v "]" }
		index($0, "## " v " - ") == 1 { $0 = "## " v }
		{ print }'
}

# docs_tag_sections <root> <dir>: for every published release tag that is not on the first-parent
# line of HEAD (a version released as a tag only), save the section of its own version, read at the
# tag, and ask the engine to add it when the changelog lacks it.
# Arguments: $1 work tree root; $2 scratch folder, relative to it. Appends to the caller's array
# 'union_opts' (rel_union_notes). Returns: 0.
docs_tag_sections() {
	local root="$1" dir="$2" rx line t obj c v text remote="" kept=()
	[ -n "$QS_BR_CHANGELOG" ] || return 0
	rx="$(fc_release_regex)"
	! has_origin || remote="$(git ls-remote --tags origin 2>/dev/null || true)"
	line="$(git rev-list --first-parent HEAD)"
	while read -r t obj c; do
		[ -n "$c" ] && [[ $t =~ $rx ]] || continue
		! grep -qx "$c" <<<"$line" || continue
		# why: a tag that origin lacks belongs to a release that is prepared but not published
		! has_origin || grep -qxF "$obj"$'\t'"refs/tags/$t" <<<"$remote" || continue
		v="$(git for-each-ref --format='%(contents:subject)' "refs/tags/$t" | sed -n 's/^Release .* (\([^()]*\))$/\1/p')"
		[ -n "$v" ] || v="${t#v}"
		case "$v" in "$REL_VERSION" | *-beta.* | *-SNAPSHOT) continue ;; esac
		text="$(REL_VERSION="$v" version_section "$c")"
		[ -n "$text" ] || continue
		{
			printf '# Changelog\n\n%s\n\n' "$text"
			git show "$c:$QS_BR_CHANGELOG" | tr -d '\r' | awk -v l="[$v]: " 'index($0, l) == 1'
		} >"$root/$dir/tag-$v.md"
		kept+=("$v=$dir/tag-$v.md")
	done < <(git for-each-ref --format='%(refname:strip=2) %(objectname) %(*objectname)' refs/tags)
	[ "${#kept[@]}" -eq 0 ] || union_opts+=(--keep "${kept[@]}")
	return 0
}

# docs_reviewed_notes: print the entry of REL_VERSION that the version ORIGINAL already holds.
# Arguments: none; reads REL_TIP REL_VERSION. Returns: 0; prints nothing when it has none.
docs_reviewed_notes() { version_section "$REL_TIP"; }

# docs_unlisted: warn about each OT of the release with changes that the reviewed entry does not
# mention, because it was released after the entry was written.
# Arguments: none; reads REL_VOTS REL_TIP REL_VERSION. Returns: 0; prints one '[warn]' line per OT.
docs_unlisted() {
	local text o rel
	[ -n "$REL_TIP" ] && [ "$REL_TIP" != diverged ] || return 0
	text="$(docs_reviewed_notes)"
	[ -n "$text" ] || return 0
	for o in ${REL_VOTS[@]+"${REL_VOTS[@]}"}; do
		rel="$(best_ref "$REL_VERSION/$o/$QS_BR_RELEASE_LEAF" || true)"
		[ -n "$rel" ] || continue
		grep -q "; $o)" <<<"$(version_section "$rel")" || continue
		grep -q "; $o)" <<<"$text" ||
			echo "[warn] the reviewed $QS_BR_CHANGELOG entry of $REL_VERSION does not mention OT $o: write it again (git docs, git changelog --escribir)"
	done
	return 0
}

# docs_write: git changelog --escribir on the checked-out '<v>/DOCS'. DOCS is rebased onto
# '<v>/ORIGINAL', then the '## <v>' entry that git release would write is written and committed
# ('docs(changelog): <v>'), and the README badge after it ('docs(readme): version <v>'). Running it
# again replaces the entry; a change of date alone is not a change.
# Arguments: none; reads REL_VERSION REL_TAG. Returns: 0; exits through die when an OT is not
# released, the tree is not clean, the rebase stops, the suite image cannot run or a hook rejects
# a commit.
docs_write() {
	local v="$REL_VERSION" orig base root changed missing
	[ -n "$QS_BR_CHANGELOG" ] || die "branches.changelog_file is empty: there is no changelog to write"
	require_clean || die "working tree not clean: commit or stash first"
	fetch_origin
	# why: a version published as a tag only is on no branch, so a plain fetch does not bring its tag
	! has_origin || git fetch -q --tags origin 2>/dev/null || true
	# why: the OTs, what blocks them and their order are those of the version release
	version_release_analyse
	if [ "${#REL_MISSING[@]}" -gt 0 ]; then
		missing="$(printf '\n  - %s' "${REL_MISSING[@]}")"
		die "the changelog of $v needs every OT released:$missing"
	fi
	orig="$(best_ref "$v/$QS_BR_LEAF" || true)"
	[ -n "$orig" ] || die "'$v/$QS_BR_LEAF' does not exist"
	base="$(best_ref "$QS_BR_MAINLINE" || true)"
	[ -n "$base" ] || die "'$QS_BR_MAINLINE' does not exist"
	if ! git merge-base --is-ancestor "$orig" HEAD; then
		say "rebasing $v/DOCS onto $orig"
		git rebase -q "$orig" || die "conflicts: resolve them, run git rebase --continue, then git changelog --escribir again"
	fi
	REL_TIP="$(git rev-parse "$orig")" REL_CL_BASE="$(git rev-parse "$base")"
	root="$(git rev-parse --show-toplevel)"
	REL_AGAIN="fix it, then run git changelog --escribir again"
	version_union_notes --write >/dev/null || die "the suite image could not run (Docker?): nothing was written"
	if [ "$(git show "HEAD:$QS_BR_CHANGELOG" 2>/dev/null | docs_undated)" = "$(docs_undated <"$QS_BR_CHANGELOG")" ]; then
		git checkout -q -- "$QS_BR_CHANGELOG"
	fi
	commit_files "docs(changelog): $v" "$QS_BR_CHANGELOG"
	changed="$(engine "$root" release-docs --version "$v" | tr -d '\r')" || die "could not update the README badge; $REL_AGAIN"
	# shellcheck disable=SC2086
	[ -z "$changed" ] || commit_files "docs(readme): version $v" $changed
	say "$QS_BR_CHANGELOG of $v is written on $v/DOCS: review it, commit your changes, then git subir and git integra"
}
