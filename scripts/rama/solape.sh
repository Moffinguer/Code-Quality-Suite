#!/usr/bin/env bash
# rama/solape.sh - git solape: the files that a branch and every other open branch both changed
# (module of git-rama.sh).
# Sourced by git-rama.sh after its option parsing; defines functions and constants only.
# why: set -euo pipefail and the variables shared between modules come from git-rama.sh
# why: a git process costs tens of milliseconds on Windows, so refs, parents and names are
# handled in bash and git is asked once per branch
# shellcheck disable=SC2034,SC2154

# solape_die MESSAGE...: print "[solape] ERROR: <message>" to stderr and exit 2.
# Arguments: the words of the message. Errors: always exits the shell.
solape_die() {
	echo "[solape] ERROR: $*" >&2
	exit 2
}

# solape_load_refs: read every local and origin branch with one git call into SOL_NAMES (order),
# SOL_L / SOL_R (local and origin commit, by branch name), SOL_TREE and SOL_SUBJECT (by commit).
# Arguments: none. Returns: 0.
solape_load_refs() {
	local ref sha tree subject name
	while IFS=$'\t' read -r ref sha tree subject; do
		case "$ref" in
		refs/heads/*)
			name="${ref#refs/heads/}"
			SOL_L[$name]="$sha"
			;;
		refs/remotes/origin/HEAD) continue ;;
		*)
			name="${ref#refs/remotes/origin/}"
			SOL_R[$name]="$sha"
			;;
		esac
		[ -n "${SOL_SEEN[$name]:-}" ] || SOL_NAMES+=("$name")
		SOL_SEEN[$name]=1
		SOL_TREE[$sha]="$tree"
		SOL_SUBJECT[$sha]="$subject"
	done < <(git for-each-ref --format='%(refname)%09%(objectname)%09%(tree)%09%(contents:subject)' refs/heads/ refs/remotes/origin/)
}

# solape_tip BRANCH: set SOL_TIP to the commit that stands for BRANCH: the origin copy when it
# holds the local one, else the local copy (best_ref). Arguments: $1 a name of SOL_NAMES.
# Returns: 0.
solape_tip() {
	local l="${SOL_L[$1]:-}" r="${SOL_R[$1]:-}"
	SOL_TIP="${l:-$r}"
	if [ -n "$l" ] && [ -n "$r" ] && [ "$l" != "$r" ]; then
		case "$(best_ref "$1")" in origin/*) SOL_TIP="$r" ;; esac
	fi
}

# solape_node BRANCH: set SOL_NODE to the path that places BRANCH in the tree, used to tell
# parents and children: '<F>' for '<F>/ORIGINAL', and the path of its task for a REVIEW-,
# QUARANTINE- or CHECKPOINT-<task> branch. Arguments: $1 branch. Returns: 0.
solape_node() {
	SOL_NODE="${1%/"$QS_BR_LEAF"}"
	if [[ $SOL_NODE =~ ^(.*)/(REVIEW|QUARANTINE|CHECKPOINT)-([^/]+)$ ]]; then
		SOL_NODE="${BASH_REMATCH[1]}/${BASH_REMATCH[3]}"
	fi
}

# solape_parent BRANCH: set SOL_PARENT to the nearest existing ORIGINAL above BRANCH, or the
# mainline. Arguments: $1 branch. Returns: 0.
solape_parent() {
	local p="${1%/*}"
	[ "${1##*/}" != "$QS_BR_LEAF" ] || p="${p%/*}/"
	p="${p%/}"
	while [ -n "$p" ]; do
		SOL_PARENT="$p/$QS_BR_LEAF"
		[ "$SOL_PARENT" = "$1" ] || [ -z "${SOL_SEEN[$SOL_PARENT]:-}" ] || return 0
		case "$p" in */*) p="${p%/*}" ;; *) p="" ;; esac
	done
	SOL_PARENT="$QS_BR_MAINLINE"
}

# solape_candidate BRANCH: whether BRANCH is an open branch of the model that is neither the
# compared branch nor one of its parents or children. Arguments: $1 branch.
# Returns: 0 to compare it, 1 to leave it out.
solape_candidate() {
	local b="$1" first="${1%%/*}"
	case "$b" in
	*/*) ;;
	*) return 1 ;;
	esac
	case "$b" in */"$QS_BR_RELEASE_LEAF" | */CHECKPOINT-*) return 1 ;; esac
	[[ $first =~ $SOL_VERSION_RE ]] || [ "$first" = "${QS_BR_NIGHTLY:-nightly}" ] || return 1
	! is_mainline "$b" && ! is_archived_branch "$b" && ! is_testing_branch "$b" || return 1
	solape_node "$b"
	case "$SOL_NODE/" in "$SOL_SELF/"*) return 1 ;; esac
	case "$SOL_SELF/" in "$SOL_NODE/"*) return 1 ;; esac
	return 0
}

# solape_load_squashed: read from the squash commits of every branch what git integra recorded
# ('Refs:' and 'Squashed:' lines) into SOL_REFS and SOL_SHAS (by child branch), and set
# SOL_IN_SQUASH to the refs whose whole history is inside a squashed tip. Arguments: none.
# Returns: 0.
solape_load_squashed() {
	local word name arrow rest all=() have=() i
	while read -r word name arrow rest; do
		case "$word" in
		Refs:) [ "$arrow" != "->" ] || SOL_REFS[$name]=1 ;;
		Squashed:)
			[ -n "$arrow" ] || continue
			SOL_SHAS[$name]+=" $arrow"
			all+=("$arrow^{commit}")
			;;
		esac
	done < <(git log -F --grep='Squashed: ' --grep='Refs: ' --format='%B' --branches --remotes)
	[ "${#all[@]}" -gt 0 ] || return 0
	while read -r word rest; do
		[ "$rest" = missing ] || have+=("--merged=$word")
	done < <(printf '%s\n' "${all[@]}" | git cat-file --batch-check='%(objectname)')
	# why: in groups, so that the command line stays below the Windows limit
	for ((i = 0; i < ${#have[@]}; i += 200)); do
		SOL_IN_SQUASH+="$(git for-each-ref "${have[@]:i:200}" --format='%(refname)' refs/heads/ refs/remotes/origin/)"$'\n'
	done
}

# solape_left_behind BRANCH TIP: whether BRANCH has no work of its own left: integrated by a
# squash, or contained in its parent. Sets SOL_PARENT. Arguments: $1 branch, $2 its commit.
# Returns: 0 to leave it out, 1 when it is open.
solape_left_behind() {
	local b="$1" tip="$2" sha ref="refs/heads/$1" p
	[ "${SOL_L[$b]:-}" = "$tip" ] || ref="refs/remotes/origin/$b"
	for sha in ${SOL_SHAS[$b]:-}; do
		[ "$sha" != "$tip" ] || return 0
		! git merge-base --is-ancestor "$tip" "$sha" 2>/dev/null || return 0
	done
	[ -n "${SOL_SHAS[$b]:-}" ] || [ -z "${SOL_REFS[$b]:-}" ] || return 0
	# why: an ORIGINAL that did not move is inside the squashed tips of its grandchildren
	if ! is_parent_branch "$b"; then
		case $'\n'"$SOL_IN_SQUASH" in *$'\n'"$ref"$'\n'*) return 0 ;; esac
	fi
	solape_parent "$b"
	p="$SOL_PARENT"
	[ -n "${SOL_SEEN[$p]:-}" ] || return 1
	if [ -z "${SOL_MERGED[$p]:-}" ]; then
		solape_tip "$p"
		SOL_MERGED[$p]=$'\n'"$(git for-each-ref --merged="$SOL_TIP" --format='%(refname)' refs/heads/ refs/remotes/origin/)"$'\n'
	fi
	case "${SOL_MERGED[$p]}" in *$'\n'"$ref"$'\n'*) return 0 ;; esac
	return 1
}

# solape_in_parent TIP: whether merging TIP into the parent SOL_PARENT would change nothing (its
# work arrived there without a record). Arguments: $1 a commit. Returns: 0 when so, 1 otherwise.
solape_in_parent() {
	local ptip tree
	[ -n "${SOL_SEEN[$SOL_PARENT]:-}" ] || return 1
	solape_tip "$SOL_PARENT"
	ptip="$SOL_TIP"
	tree="$(git merge-tree --write-tree --no-messages "$ptip" "$1" 2>/dev/null)" || return 1
	[ "$tree" = "${SOL_TREE[$ptip]}" ]
}

# solape_shared TIP OTHER: set SOL_FILES to the files that both commits changed since their
# common base and SOL_STATE (by file) to "same file" or "will conflict". The files that only the
# release commits write are not listed. Arguments: $1 the compared commit, $2 the other one.
# Returns: 0. Errors: exits 2 through solape_die when git cannot merge the two.
solape_shared() {
	local f out rc=0 theirs=() conflicts=$'\n'
	local -A other=()
	SOL_FILES=()
	SOL_STATE=()
	if ! out="$(git -c core.quotePath=false diff --name-only --no-renames "$1...$2" 2>/dev/null)"; then
		echo "[solape] WARN: no common history with ${2:0:10}; left out" >&2
		return 0
	fi
	[ -n "$out" ] || return 0
	while IFS= read -r f; do
		release_owned_file "$f" || other[$f]=1
	done <<<"$out"
	[ "${#other[@]}" -gt 0 ] || return 0
	out="$(git -c core.quotePath=false diff --name-only --no-renames "$2...$1")"
	[ -n "$out" ] || return 0
	while IFS= read -r f; do
		[ -z "${other[$f]:-}" ] || theirs+=("$f")
	done <<<"$out"
	[ "${#theirs[@]}" -gt 0 ] || return 0
	out="$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$1" "$2")" || rc=$?
	[ "$rc" -le 1 ] || solape_die "git merge-tree failed for ${2:0:10}"
	[ "$rc" = 0 ] || conflicts+="${out#*$'\n'}"$'\n'
	for f in "${theirs[@]}"; do
		SOL_FILES+=("$f")
		case "$conflicts" in
		*$'\n'"$f"$'\n'*) SOL_STATE[$f]="will conflict" ;;
		*) SOL_STATE[$f]="same file" ;;
		esac
	done
}

# solape_json TEXT: set SOL_JSON to TEXT as a quoted JSON string. Arguments: $1 text. Returns: 0.
solape_json() {
	local s="${1//\\/\\\\}"
	s="${s//\"/\\\"}"
	s="${s//$'\t'/\\t}"
	s="${s//[[:cntrl:]]/ }"
	SOL_JSON="\"$s\""
}

# cmd_solape [branch] [--json]: compare a branch (default: the current one) with every other open
# branch, local and on origin, after fetching origin, and print the files that both changed
# since their common base, each as "same file" or "will conflict" (git merge-tree; no branch,
# index or work tree changes). Left out: parents and children of the branch, integrated
# branches, mainline, RELEASE, TESTING, CHECKPOINT, unmerged/ and agent/ branches.
# Arguments: $1 optional branch name, --json for one JSON object on stdout.
# Exit status: 0 no overlap, 1 overlap, 2 error (always exits the shell).
cmd_solape() {
	set -E
	trap 'exit 2' ERR
	local a target="" json=0 fetched=true tip b otip f subject version compared=0 found=0 sep="" fsep
	local SOL_SELF SOL_NODE SOL_TIP SOL_PARENT SOL_JSON SOL_IN_SQUASH="" SOL_VERSION_RE
	local -a SOL_NAMES=() SOL_FILES=()
	local -A SOL_L=() SOL_R=() SOL_SEEN=() SOL_TREE=() SOL_SUBJECT=() SOL_REFS=() SOL_SHAS=() SOL_MERGED=() SOL_STATE=()
	for a in "$@"; do
		case "$a" in
		--json) json=1 ;;
		-*) solape_die "unknown option '$a' (solape: [branch] [--json])" ;;
		*)
			[ -z "$target" ] || solape_die "one branch at most (solape: [branch] [--json])"
			target="${a#origin/}"
			;;
		esac
	done
	git rev-parse --git-dir >/dev/null 2>&1 || solape_die "not a git repository"
	if has_origin && ! GIT_TERMINAL_PROMPT=0 git fetch -q --prune origin >/dev/null 2>&1 </dev/null; then
		fetched=false
		echo "[solape] WARN: origin cannot be reached; comparing with what is local" >&2
	fi
	[ -n "$target" ] || target="$(current_branch)" || solape_die "no current branch: name one (git solape <branch>)"
	solape_load_refs
	[ -n "${SOL_SEEN[$target]:-}" ] || solape_die "no branch '$target', local or on origin"
	solape_tip "$target"
	tip="$SOL_TIP"
	SOL_VERSION_RE="$(_br_level_re 1)"
	# why: an agent's local branch stands for its final branch, which is then not "another" one
	SOL_SELF="$target"
	if [[ $target =~ ^agent/([0-9]+\.[0-9]+\.[0-9]+)-([A-Za-z0-9_]+)-(.+)$ ]]; then
		SOL_SELF="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}/${BASH_REMATCH[3]}"
	fi
	solape_node "$SOL_SELF"
	SOL_SELF="$SOL_NODE"
	solape_load_squashed

	if [ "$json" = 1 ]; then
		solape_json "$target"
		printf '{"branch":%s,"fetched":%s,"overlaps":[' "$SOL_JSON" "$fetched"
	fi
	for b in "${SOL_NAMES[@]}"; do
		# why: every branch descends from the mainline, so nothing overlaps with it
		! is_mainline "$target" || break
		solape_candidate "$b" || continue
		solape_tip "$b"
		otip="$SOL_TIP"
		if solape_left_behind "$b" "$otip"; then continue; fi
		compared=$((compared + 1))
		solape_shared "$tip" "$otip"
		[ "${#SOL_FILES[@]}" -gt 0 ] || continue
		solape_parent "$b"
		if solape_in_parent "$otip"; then continue; fi
		found=$((found + 1))
		version="${b%%/*}"
		subject="${SOL_SUBJECT[$otip]}"
		if [ "$json" = 0 ]; then
			printf '%s  (%s)  "%s"\n' "$b" "$version" "$subject"
			for f in "${SOL_FILES[@]}"; do printf '   %-13s  %s\n' "${SOL_STATE[$f]}" "$f"; done
			continue
		fi
		solape_json "$b"
		printf '%s{"branch":%s,' "$sep" "$SOL_JSON"
		sep=","
		solape_json "$version"
		printf '"version":%s,' "$SOL_JSON"
		solape_json "$subject"
		printf '"subject":%s,"files":[' "$SOL_JSON"
		fsep=""
		for f in "${SOL_FILES[@]}"; do
			solape_json "$f"
			printf '%s{"path":%s,"state":"%s"}' "$fsep" "$SOL_JSON" "${SOL_STATE[$f]}"
			fsep=","
		done
		printf ']}'
	done
	if [ "$json" = 1 ]; then
		printf ']}\n'
	elif [ "$found" = 0 ]; then
		echo "[solape] $target: no overlap ($compared open branch(es) compared)"
	else
		echo "[solape] $target: overlap with $found of $compared open branch(es)"
	fi
	[ "$found" = 0 ] || exit 1
	exit 0
}
