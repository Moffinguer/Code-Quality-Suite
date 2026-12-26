#!/usr/bin/env bash
# qs-alias: copia
# git-copia.sh (git alias: git copia) - one clone per task, next to the main folder, so that agents
# and people work at the same time without sharing an index or a checkout.
#   git copia <task> [branch]   create <repo>-tasks/<task> on <branch> (default: the current one)
# A copy has its own hooks (a pinned copy of the suite), index and state; its origin is the server
# of the main folder. Of the ignored files only the rules file and the AI files of the suite are
# copied, never a secret.

set -euo pipefail

COPY_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "$COPY_SCRIPTS/require-bash.sh"
qs_require_bash || exit 1
# shellcheck disable=SC1091
. "$COPY_SCRIPTS/git-flow-lib.sh"
# shellcheck disable=SC1091
. "$COPY_SCRIPTS/qs-common.sh"
# shellcheck disable=SC1091
. "$COPY_SCRIPTS/qs-shared.sh"
# shellcheck disable=SC2034 # why: the tag of the messages of qs_die and qs_say
QS_TAG=copia

# why: the ignored files the suite itself creates; any other ignored file may hold a secret
AI_ROOTS=(AGENTS.md CLAUDE.md GEMINI.md opencode.json .gemini/settings.json .claude/settings.json
	.claude/agents .claude/skills .claude/hooks .agents/skills .opencode/agents knowledge)

# copy_usage: print the syntax. Arguments: none. Returns: 0.
copy_usage() {
	sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# copy_context: set MAIN (the main folder), MAIN_GD (its git dir), TASKS (<repo>-tasks) and STATE
# (one file per copy, in MAIN_GD). From inside a copy MAIN is the folder that made it.
# Arguments: none (the current directory is inside a repository). Returns: 0.
# Errors: exits 1 outside a repository or when the main folder is gone.
copy_context() {
	local m
	m="$(git config --local --get qs.copy.main 2>/dev/null || true)"
	[ -n "$m" ] || m="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
	# why: git sets these for aliases; with them a git command in another folder reads this one
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_NAMESPACE
	MAIN="$(cd "$m" 2>/dev/null && pwd)" || qs_die "the main folder '$m' is not there"
	cd "$MAIN"
	MAIN_GD="$(git rev-parse --absolute-git-dir)" || qs_die "'$MAIN' is not a repository"
	TASKS="$(dirname "$MAIN")/$(basename "$MAIN")-tasks"
	STATE="$MAIN_GD/quality-suite/copies"
}

# copy_check_task TASK: a task name follows the rule of a branch segment, so it can never name a
# folder outside <repo>-tasks/. Arguments: $1 the name. Returns: 0. Errors: exits 1 when invalid.
copy_check_task() {
	QS_POLICY_NO_DOCKER=1 qs_policy_load
	if LC_ALL=C grep -q '[^ -~]' <<<"$1" || ! [[ $1 =~ $QS_BR_SEGMENT ]] || [[ $1 == */* ]]; then
		qs_die "'$1' is not a task name (it must match $QS_BR_SEGMENT)"
	fi
}

# is_secret PATH: tell whether the name of PATH is that of a file holding secrets.
# Arguments: $1 a path. Returns: 0 secret, 1 not.
is_secret() {
	case "${1##*/}" in
	.env | .env.* | *.env | *.key | *.pem | *.p12 | *.pfx | *.jks | *.keystore | *.crt | *.cer | *.der | *.ppk | id_rsa* | id_dsa* | id_ecdsa* | id_ed25519*) return 0 ;;
	esac
	return 1
}

# ai_ignored DIR: print (NUL separated) the ignored files and links of AI_ROOTS in the folder DIR.
# Links are listed, never followed. Arguments: $1 a repository folder. Returns: 0.
ai_ignored() {
	(
		cd "$1"
		for r in "${AI_ROOTS[@]}"; do
			# why: check-ignore fails on a path beyond a symbolic link, for the whole batch
			if [ -L "$(dirname "$r")" ] || { [ ! -e "$r" ] && [ ! -L "$r" ]; }; then continue; fi
			find "$r" \( -type f -o -type l \) -print0
		done | git check-ignore -z --stdin || true
	)
}

# copy_one REL DEST: copy the ignored AI file or link REL of the main folder into DEST. A link is
# made again only when it points at the shared home; a file of the branch is never overwritten.
# Arguments: $1 path relative to the repository, $2 the copy. Returns: 0 copied (or already
# there), 1 left out.
copy_one() {
	local rel="$1" dest="$2" dir
	is_secret "$rel" && return 1
	[ ! -e "$dest/$rel" ] || return 0
	dir="$(dirname "$dest/$rel")"
	mkdir -p "$dir"
	# why: a tracked link of the branch could send the file out of the copy
	case "$(cd "$dir" && pwd -P)/" in "$(cd "$dest" && pwd -P)/"*) ;; *) return 1 ;; esac
	if [ -L "$MAIN/$rel" ]; then
		[ "$MAIN/$rel" -ef "$(qs_shared_home)/$rel" ] && qs_shared_link "$dest" "$rel"
		return
	fi
	cp "$MAIN/$rel" "$dest/$rel"
	chmod u+w "$dest/$rel"
}

# copy_left_out ENTRY COPIED: print the ignored entry of the main folder that the copy did not
# get; a folder that was copied in part is walked. Arguments: $1 a path relative to MAIN (folders
# end in /), $2 the copied paths, one per line with a leading and a final newline. Returns: 0.
copy_left_out() {
	local e="$1" copied="$2" child nl=$'\n'
	[[ $copied != *"$nl$e$nl"* ]] || return 0
	if [[ $e == */ && $copied == *"$nl$e"* ]]; then
		while IFS= read -r child; do
			[ ! -d "$MAIN/$e$child" ] || [ -L "$MAIN/$e$child" ] || child="$child/"
			copy_left_out "$e$child" "$copied"
		done < <(ls -A "$MAIN/$e")
		return 0
	fi
	printf '%s\n' "$e"
}

# copy_report COPIED: name the ignored files of the main folder that were left out, secrets first,
# at most 30 lines. Arguments: $1 the copied paths, as in copy_left_out. Returns: 0.
copy_report() {
	local e all="" n
	while IFS= read -r -d '' e; do
		all+="$(copy_left_out "$e" "$1")"$'\n'
	done < <(git -c core.quotePath=false ls-files -z -o -i --exclude-standard --directory)
	all="$(sed '/^$/d' <<<"$all" | while IFS= read -r e; do
		if is_secret "$e"; then echo "0 $e"; else echo "1 $e"; fi
	done | sort | cut -c3-)"
	[ -n "$all" ] || return 0
	n="$(wc -l <<<"$all" | tr -d ' ')"
	qs_say "not copied (ignored files stay in the main folder):"
	sed -n '1,30s/^/  /p' <<<"$all"
	[ "$n" -le 30 ] || echo "  ... and $((n - 30)) more"
}

# copy_files DEST SUITE PIN: give the copy the real rules file, the ignored AI files and the local
# ignore rules of the main folder, and name what was left out.
# Arguments: $1 the copy, $2 suite folder of the main folder, $3 suite folder of the copy (the
# paths to $2 in the copied files are rewritten to it). Returns: 0.
copy_files() {
	local dest="$1" old="$2" pin="$3" rel copied=$'\n' files=()
	cat "$MAIN_GD/info/exclude" >>"$dest/.git/info/exclude" 2>/dev/null || true
	if [ -f .quality-rules.json ]; then
		cp .quality-rules.json "$dest/.quality-rules.json"
		copied+=".quality-rules.json"$'\n'
	fi
	while IFS= read -r -d '' rel; do
		if copy_one "$rel" "$dest"; then
			copied+="$rel"$'\n'
			files+=("$rel")
			# why: the .gitignore of the branch may not list it yet, and it must stay ignored
			printf '/%s\n' "$rel" >>"$dest/.git/info/exclude"
		fi
	done < <(ai_ignored "$MAIN")
	if [ "$old" != "$pin" ]; then
		for rel in AGENTS.md .claude/settings.json; do
			[ -f "$dest/$rel" ] && [ ! -L "$dest/$rel" ] || continue
			sed "s|${old//|/\\|}/|${pin//|/\\|}/|g" "$dest/$rel" >"$dest/$rel.tmp" && cat "$dest/$rel.tmp" >"$dest/$rel"
			rm -f "$dest/$rel.tmp"
		done
	fi
	copy_manifest "$dest" ${files[@]+"${files[@]}"}
	copy_report "$copied"
}

# copy_manifest DEST FILE...: record the content of the copied files, so that a later edit in the
# copy can be told from an untouched file. Arguments: $1 the copy, then paths relative to it.
# Returns: 0.
copy_manifest() {
	local dest="$1" f
	shift
	mkdir -p "$dest/.git/quality-suite"
	for f in "$@"; do
		[ -L "$dest/$f" ] || [ ! -f "$dest/$f" ] ||
			printf '%s %s\n' "$(git hash-object --no-filters "$dest/$f")" "$f"
	done >"$dest/.git/quality-suite/copied"
}

# copy_server_url: print the URL of the server of the main folder; a relative one is resolved
# against the main folder. Arguments: none. Returns: 0; exits 1 when there is no origin.
copy_server_url() {
	local url
	url="$(git config --get remote.origin.url)" || qs_die "the main folder has no 'origin' remote"
	case "$url" in
	/* | ?:* | *://* | *@*:*) ;;
	*) [ ! -d "$url" ] || url="$(qs_native_path "$(cd "$url" && pwd)")" ;;
	esac
	printf '%s' "$url"
}

# copy_config DEST: give the copy the identity, credential, URL and line-ending settings of the
# main folder's local config. Arguments: $1 the copy. Returns: 0.
copy_config() {
	local rec key val
	while IFS= read -r -d '' rec; do
		key="${rec%%$'\n'*}"
		val="${rec#*$'\n'}"
		case "$key" in
		core.autocrlf | core.eol | core.longpaths | core.sshcommand | commit.gpgsign | tag.gpgsign)
			git -C "$1" config "$key" "$val"
			;;
		user.* | gpg.* | credential.* | url.* | remote.origin.pushurl) git -C "$1" config --add "$key" "$val" ;;
		esac
	done < <(git config --local -z --get-regexp '^(user|gpg|credential|url|core|commit|tag|remote)\.' || true)
}

# copy_clone DEST BRANCH URL: clone the main folder into the empty folder DEST, point origin at
# the server, fetch it, and leave BRANCH as the only local branch, checked out. BRANCH starts at
# the main folder's commits when they are not all on the server.
# Arguments: $1 the copy, $2 branch name, $3 server URL. Returns: 0; exits 1 when the server
# cannot be fetched or the branch does not exist.
copy_clone() {
	local dest="$1" b="$2" url="$3" ref mine theirs start
	# why: no template and no hooks path, so no hook runs before the copy is installed
	git -c core.hooksPath=/dev/null clone -q --no-checkout --no-tags --template= "$MAIN" "$dest"
	mkdir -p "$dest/.git/info" "$dest/.git/hooks"
	copy_config "$dest"
	git -C "$dest" config qs.copy.main "$(qs_native_path "$MAIN")"
	git -C "$dest" remote set-url origin "$url"
	git -C "$dest" config --unset remote.origin.tagOpt || true
	# why: the refs of the clone are the main folder's branches, not what the server has
	git -C "$dest" for-each-ref --format='delete %(refname)' refs/remotes | git -C "$dest" update-ref --no-deref --stdin
	git -C "$dest" fetch -q --prune --tags origin || qs_die "cannot fetch the server of the main folder"
	mine="$(git rev-parse -q --verify "refs/heads/$b^{commit}" || true)"
	theirs="$(git -C "$dest" rev-parse -q --verify "refs/remotes/origin/$b^{commit}" || true)"
	start="$mine"
	if [ -z "$mine" ] || { [ -n "$theirs" ] && git -C "$dest" merge-base --is-ancestor "$mine" "$theirs"; }; then
		start="$theirs"
	fi
	[ -n "$start" ] || qs_die "branch '$b' is neither in the main folder nor on origin (create it: git nr)"
	[ "$start" = "$theirs" ] || qs_say "note: '$b' has commits of the main folder that are not on origin"
	git -C "$dest" symbolic-ref HEAD "refs/heads/$b"
	while IFS= read -r ref; do
		[ "$ref" = "refs/heads/$b" ] || git -C "$dest" update-ref -d "$ref"
	done < <(git -C "$dest" for-each-ref --format='%(refname)' refs/heads)
	git -C "$dest" update-ref "refs/heads/$b" "$start"
	git -C "$dest" reset -q --hard
	[ -z "$theirs" ] || git -C "$dest" branch -q --set-upstream-to="origin/$b" "$b"
}

# copy_install DEST SUITE: install the hooks and aliases of a pinned copy of SUITE into DEST, with
# the settings of the main folder. Arguments: $1 the copy, $2 suite folder of the main folder.
# Returns: 0 and prints the suite folder the copy uses; exits 1 when the install fails.
copy_install() {
	local dest="$1" suite="$2" env image out
	env="$(git rev-parse --path-format=absolute --git-path hooks)/quality-suite.env"
	[ ! -f "$env" ] || cp "$env" "$dest/.git/hooks/quality-suite.env"
	image="$(sed -n 's/^QUALITY_SUITE_IMAGE="\(.*\)"$/\1/p' "$env" 2>/dev/null || true)"
	# why: QS_DEV_SUITE=0, a copy must never follow the branch checked out in the suite folder
	out="$(QS_DEV_SUITE=0 QS_SKIP_IMAGE=1 QS_SHARED=0 QS_REPO_FILES=0 QS_SKIP_RULES_UPGRADE=1 \
		QUALITY_SUITE_IMAGE="$image" bash "$suite/install.sh" "$dest" 2>&1)" || {
		printf '%s\n' "$out" >&2
		qs_die "the suite could not be installed in the copy"
	}
	sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$dest/.git/hooks/quality-suite.env"
}

# copy_remove_tree DIR: delete a folder without ever following a link or junction out of it.
# Arguments: $1 the folder. Returns: 0; non-zero when a file cannot be deleted.
copy_remove_tree() {
	local l
	while IFS= read -r -d '' l; do qs_unlink "$l"; done < <(find "$1" -type l -print0)
	chmod -R u+w "$1" 2>/dev/null || true
	rm -rf "$1"
}

# copy_create TASK [BRANCH]: create the copy of a task.
# Arguments: $1 task name, $2 branch (default: the current branch of the folder it is run from).
# Returns: 0. Errors: exits 1 on a bad name or branch, an existing folder or a failed step; the
# half-made folder is removed.
copy_create() {
	local task="$1" b="$2" dest suite url pin
	copy_check_task "$task"
	[ -n "$b" ] || b="$HERE_BRANCH"
	[ -n "$b" ] || qs_die "detached HEAD: name the branch (git copia $task <branch>)"
	git check-ref-format "refs/heads/$b" || qs_die "'$b' is not a branch name"
	dest="$TASKS/$task"
	url="$(copy_server_url)"
	suite="$(sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"$/\1/p' "$(git rev-parse --path-format=absolute --git-path hooks)/quality-suite.env" 2>/dev/null || true)"
	[ -f "$suite/install.sh" ] || suite="$(dirname "$COPY_SCRIPTS")"
	mkdir -p "$TASKS" "$STATE"
	if [ -L "$dest" ] || ! mkdir "$dest" 2>/dev/null; then qs_die "'$dest' already exists"; fi
	# why global: the trap runs after the function and its locals are gone
	UNFINISHED="$dest"
	trap '[ -z "$UNFINISHED" ] || { cd "$MAIN"; copy_remove_tree "$UNFINISHED"; }' EXIT
	copy_clone "$dest" "$b" "$url"
	pin="$(copy_install "$dest" "$suite")"
	copy_files "$dest" "$suite" "$pin"
	printf '%s\n' "$b" >"$STATE/$task"
	UNFINISHED=""
	qs_say "created $(qs_native_path "$dest") on $b (hooks of $(basename "$pin"))"
}

# copy_main ARGS...: run the command. Arguments: as in the header. Returns: the status of the
# action. Errors: exits 1 on an unknown option or missing argument.
copy_main() {
	local action="${1:-}"
	case "$action" in
	-h | --help)
		copy_usage
		return 0
		;;
	"")
		copy_usage >&2
		return 1
		;;
	esac
	HERE_BRANCH="$(git branch --show-current)" || qs_die "not a git repository"
	copy_context
	case "$action" in
	-*) qs_die "unknown option '$action' (git copia --help)" ;;
	*)
		[ "$#" -le 2 ] || qs_die "usage: git copia <task> [branch]"
		copy_create "$1" "${2:-}"
		;;
	esac
}

copy_main "$@"
