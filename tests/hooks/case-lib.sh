#!/usr/bin/env bash
# Helpers shared by tests/hooks/run.sh and the case files in tests/hooks/cases/.
# run.sh exports SUITE (the suite checkout), T (the temp dir), the fake docker on PATH and
# the isolated git/HOME settings, then calls run_cases. A case file is run as its own bash
# process; it sources this file and uses ok, fail and case_sandbox.

# fail MESSAGE...: print "FAIL: <message>" to stderr and exit 1. A case that sets CASE_NAME
# gets "<CASE_NAME>: " in front of the message.
fail() {
	echo "FAIL: ${CASE_NAME:+$CASE_NAME: }$*" >&2
	exit 1
}

# sedi SED_ARGS... FILE: portable `sed -i` (BSD needs a suffix); edits FILE in place, leaves no backup.
sedi() {
	local f="${!#}"
	sed -i.bak "$@" && rm -f "$f.bak"
}

# ok MESSAGE...: print "ok   <message>" to stdout, prefixed like fail when CASE_NAME is set.
ok() { echo "ok   ${CASE_NAME:+$CASE_NAME: }$*"; }

# case_sandbox [FLOW]: create a fresh repo with the suite installed, a bare "origin" and an
# initial commit on branch develop, then cd into it. Sets CASE_REPO (a unique "$T/case-XXXX"
# folder; the bare origin is "$CASE_REPO.git"). When FLOW (squash or merge) is given it is
# written to branches.flow of the repo's rules file.
# Errors: exits 1 through fail when HOME, QS_HOME or GIT_CONFIG_GLOBAL is not under $T (the
# case would touch the real configuration), when the install or the first commit does not
# work.
case_sandbox() {
	local flow="${1:-}" name
	[ -n "${T:-}" ] || fail "case_sandbox: T is not set; run the cases through tests/hooks/run.sh"
	# why: a case run on its own must never write to the real global configuration
	for name in HOME QS_HOME GIT_CONFIG_GLOBAL; do
		case "${!name:-}" in
		"$T"/?*) ;;
		*) fail "case_sandbox: $name='${!name:-}' is not under $T; refusing to run" ;;
		esac
	done
	# why: mktemp gives a unique name; counting folders would also count the origin folders
	CASE_REPO="$(mktemp -d "$T/case-XXXX")" || fail "cannot create a case folder in $T"
	git init -q --bare "$CASE_REPO.git"
	git init -q -b develop "$CASE_REPO"
	cd "$CASE_REPO" || fail "cannot enter $CASE_REPO"
	git config user.email t@example.com
	git config user.name tester
	bash "$SUITE/install.sh" "$CASE_REPO" >/dev/null || fail "install in $CASE_REPO"
	git remote add origin "$CASE_REPO.git"
	printf '# sandbox\n' >README.md
	git add README.md
	# why: the rules file is created by the first commit
	git commit -q -m "chore: initial" || fail "initial commit in $CASE_REPO"
	if [ -n "$flow" ]; then
		case_set_flow "$flow"
	fi
	git push -q origin develop 2>/dev/null || fail "push develop in $CASE_REPO"
}

# case_pr_forge_setup [wrapper]: the fixture of the pull request cases, private to the calling
# case: a unique folder under $T holds the fake gh (tests/hooks/fake-gh-forge, put first on PATH,
# state in FAKE_GH) and, with the word "wrapper", a git exec-path whose git answers
# `git remote get-url origin` with $FORGE_URL (empty: the real answer; the case sets it), so the
# forge layer sees a GitHub origin while git pushes to the bare folder. A git identity is exported
# (GIT_AUTHOR_* and GIT_COMMITTER_*) so that every repo the case creates can commit, whatever
# the global configuration holds. Exports FAKE_GH, PATH, FORGE_URL and, with the wrapper,
# GIT_EXEC_PATH. Errors: exits 1 through fail when T is unset or a step does not work.
case_pr_forge_setup() {
	local dir real_exec f
	[ -n "${T:-}" ] || fail "case_pr_forge_setup: T is not set; run the cases through tests/hooks/run.sh"
	dir="$(mktemp -d "$T/prforge-XXXX")" || fail "cannot create a fixture folder in $T"
	export FAKE_GH="$dir/gh"
	mkdir -p "$FAKE_GH/resp" "$dir/bin"
	cp "$SUITE/tests/hooks/fake-gh-forge" "$dir/bin/gh"
	chmod +x "$dir/bin/gh"
	export PATH="$dir/bin:$PATH"
	export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=t@example.com
	export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=t@example.com
	export FORGE_URL=""
	[ "${1:-}" = wrapper ] || return 0
	real_exec="$(git --exec-path)"
	mkdir -p "$dir/exec"
	for f in "$real_exec"/*; do ln -s "$f" "$dir/exec/$(basename "$f")"; done
	rm -f "$dir/exec/git"
	cat >"$dir/exec/git" <<WRAP
#!/usr/bin/env bash
if [ "\${FORGE_URL:-}" ] && [ "\$*" = "remote get-url origin" ]; then echo "\$FORGE_URL"; exit 0; fi
exec "$real_exec/git" "\$@"
WRAP
	chmod +x "$dir/exec/git"
	export GIT_EXEC_PATH="$dir/exec"
}

# case_set_branch KEY VALUE: write VALUE to branches.KEY of the rules file of the current repo.
# Errors: exits 1 through fail when the file cannot be edited.
case_set_branch() {
	python3 - "$1" "$2" <<'PY' || fail "case_set_branch: cannot set $1 to $2"
import json, sys
p = ".quality-rules.json"
d = json.load(open(p))
d.setdefault("branches", {})[sys.argv[1]] = sys.argv[2]
json.dump(d, open(p, "w"), indent=2)
PY
}

# case_set_flow FLOW: write FLOW (squash or merge) to branches.flow of the sandbox rules file.
# Errors: exits 1 through fail when the file cannot be edited.
case_set_flow() { case_set_branch flow "$1"; }

# case_changelog_keeps REV VERSION...: whether CHANGELOG.md at REV has, for exactly these versions
# and in this order, one linked section each and one link definition each (needs branches.tag_url).
# Returns: 0 when so, 1 otherwise.
case_changelog_keeps() {
	local cl v
	cl="$(git show "$1:CHANGELOG.md")"
	shift
	[ "$(sed -n 's/^## \[\([^]]*\)\] - .*/\1/p' <<<"$cl" | tr '\n' ' ')" = "$* " ] || return 1
	for v in "$@"; do
		[ "$(grep -c "^\[$v\]: " <<<"$cl")" = 1 ] || return 1
	done
}

# case_push_merge_flow PUSH_ARGS...: run "git push -q PUSH_ARGS" with branches.flow = merge in the
# sandbox rules file, then put flow = squash back. A case needs it to push a merge commit that
# integrates a child into an ORIGINAL (the historical RC1 shape): pre-push refuses it under squash.
# why: the guard has no one-shot bypass variable, and the rules file is the sandbox's own copy
# Returns: the status of git push.
case_push_merge_flow() {
	local rc=0
	case_set_flow merge
	git push -q "$@" 2>/dev/null || rc=$?
	case_set_flow squash
	return "$rc"
}

# plumb_commit WHERE BRANCH FILE TEXT SUBJECT: one commit that writes TEXT (plus a newline) into
# FILE on top of BRANCH, made with plumbing in the current case repo: no hook runs (the fixture
# stands for a commit someone else made). WHERE is local (only refs/heads/BRANCH moves), origin
# (only BRANCH on origin moves, on top of origin/BRANCH; origin/BRANCH is fetched) or both. A
# checked-out BRANCH gets its work tree reset to the new commit. Prints the commit id.
# Errors: exits 1 through fail when a step does not work.
plumb_commit() {
	local where="$1" b="$2" f="$3" text="$4" s="$5" parent idx blob tree c
	idx="$(git rev-parse --absolute-git-dir)/plumb.idx"
	parent="refs/heads/$b"
	[ "$where" != origin ] || parent="refs/remotes/origin/$b"
	blob="$(printf '%s\n' "$text" | git hash-object -w --stdin)" || fail "plumb_commit: blob of $f"
	if ! GIT_INDEX_FILE="$idx" git read-tree "$parent" ||
		! GIT_INDEX_FILE="$idx" git update-index --add --cacheinfo "100644,$blob,$f" ||
		! tree="$(GIT_INDEX_FILE="$idx" git write-tree)"; then
		fail "plumb_commit: tree for $f on $b"
	fi
	rm -f "$idx"
	c="$(git commit-tree "$tree" -p "$parent" -m "$s")" || fail "plumb_commit: commit $s"
	if [ "$where" != origin ]; then
		git update-ref "refs/heads/$b" "$c" || fail "plumb_commit: move $b"
		[ "$(git branch --show-current)" != "$b" ] || git reset -q --hard "$c"
	fi
	if [ "$where" != local ]; then
		git update-ref refs/plumb/tip "$c"
		git -C "$CASE_REPO.git" fetch -q --no-tags "$CASE_REPO" "+refs/plumb/tip:refs/heads/$b" || fail "plumb_commit: origin $b"
		git update-ref -d refs/plumb/tip
		git fetch -q origin || fail "plumb_commit: fetch"
	fi
	printf '%s\n' "$c"
}

# case_commit FILE TEXT SUBJECT [BODY]: write TEXT (plus a newline) into FILE, add it and commit
# it on the current branch of the case repo, with the hooks.
# Arguments: $1 file, $2 content, $3 commit subject, $4 optional commit body. Returns: 0.
# Errors: exits 1 through fail (naming the subject and the branch) when the commit is refused.
case_commit() {
	printf '%s
' "$2" >"$1"
	git add "$1"
	if [ -n "${4:-}" ]; then
		git commit -q -m "$3" -m "$4" || fail "commit '$3' on $(git branch --show-current)"
	else
		git commit -q -m "$3" || fail "commit '$3' on $(git branch --show-current)"
	fi
}

# case_tree_commit PARENT TREE SUBJECT: make a commit with git commit-tree (no hook runs), whose
# message is SUBJECT plus the Files: block of the change from PARENT to TREE, so it also passes
# the CI flow checks (messages) when it is pushed. Prints the new commit id.
# Arguments: $1 parent commit, $2 tree-ish of the new commit, $3 subject (Conventional, ASCII).
# Errors: exits 1 through fail when the commit cannot be made.
case_tree_commit() {
	local parent="$1" tree="$2" subject="$3" block
	# shellcheck source=scripts/commit-files-lib.sh
	. "$SUITE/scripts/commit-files-lib.sh"
	block="$(qs_files_block "$parent" "$tree")"
	git commit-tree "$tree" -p "$parent" -m "$subject" -m "$block" || fail "case_tree_commit: $subject"
}

# case_tree_with COMMIT FILE TEXT: print the id of a tree that is the tree of COMMIT plus FILE
# holding TEXT (and a newline); nothing in the work tree or the index changes.
# Arguments: $1 commit-ish, $2 file path, $3 file content. Errors: exits 1 through fail.
case_tree_with() {
	local idx blob tree
	idx="$(git rev-parse --absolute-git-dir)/plumb-with.idx"
	blob="$(printf '%s\n' "$3" | git hash-object -w --stdin)" || fail "case_tree_with: blob of $2"
	if ! GIT_INDEX_FILE="$idx" git read-tree "$1" ||
		! GIT_INDEX_FILE="$idx" git update-index --add --cacheinfo "100644,$blob,$2" ||
		! tree="$(GIT_INDEX_FILE="$idx" git write-tree)"; then
		rm -f "$idx"
		fail "case_tree_with: tree of $1 plus $2"
	fi
	rm -f "$idx"
	printf '%s\n' "$tree"
}

# case_flow_eval CODE | CMD [ARG...]: run in a subshell that has scripts/git-flow-lib.sh loaded
# with the policy of the current case repo (qs_policy_load, as the hooks do). A single argument
# is shell CODE and is eval'ed (it may set QS_* variables or chain commands); several arguments
# are a command with its arguments, run as given.
# Returns: the status of CODE or CMD; its output is printed.
case_flow_eval() {
	(
		# shellcheck source=/dev/null
		. "$SUITE/scripts/git-flow-lib.sh"
		qs_policy_load
		if [ "$#" -eq 1 ]; then eval "$1"; else "$@"; fi
	)
}

# case_state [NAMESPACE...]: print every ref under the NAMESPACEs (default refs/heads) with its
# object, then the current branch and the work tree status. Two prints that are equal prove
# that a refused or preview command changed nothing.
# Arguments: ref namespaces such as refs/heads refs/tags. Returns: 0.
case_state() {
	git for-each-ref --format='%(refname) %(objectname)' "${@:-refs/heads}"
	git branch --show-current
	git status --porcelain
}

# case_refused PATTERN CMD [ARG...]: the command must fail and its output (stdout and stderr)
# must contain PATTERN as a fixed string.
# Arguments: $1 text expected in the refusal, then the command. Returns: 0 when refused with the
# text. Errors: exits 1 through fail when the command succeeds or prints no PATTERN.
case_refused() {
	local word="$1" out
	shift
	if out="$("$@" 2>&1)"; then fail "not refused: $*"; fi
	grep -qF -- "$word" <<<"$out" || fail "refused without '$word': $* -> $out"
}

# case_squash_msg SUBJECT FILE: write the message git proposes for the pending squash
# (.git/SQUASH_MSG), under SUBJECT, into FILE.
# Arguments: $1 subject, $2 file. Returns: 0. Errors: exits 1 through fail when it cannot write.
case_squash_msg() {
	{
		printf '%s\n\n' "$1"
		cat .git/SQUASH_MSG
	} >"$2" || fail "cannot write the squash message"
}

# case_on_origin BRANCH: succeed when the branch exists on origin.
# Arguments: $1 branch name. Returns: 0 when it exists, 1 otherwise.
case_on_origin() { [ -n "$(git ls-remote --heads origin "refs/heads/$1")" ]; }

# case_local_has BRANCH: succeed when the local branch exists.
# Arguments: $1 branch name. Returns: 0 when it exists, 1 otherwise.
case_local_has() { git rev-parse -q --verify "refs/heads/$1" >/dev/null; }

# case_fresh_tree VERSION OT RF: a squash sandbox with the tree VERSION/OT/RF, one integrated
# branch a (local and on origin) and RF/ORIGINAL checked out and pushed.
# Arguments: $1 version, $2 OT name, $3 RF name (for example 9.0.0 500 RF1).
# Errors: exits 1 through fail when a step does not work.
case_fresh_tree() {
	local rf="$1/$2/$3"
	case_sandbox squash
	# why: the three np calls build the tree one level at a time; any failure aborts the case
	if ! { git np "$1" && git np "$2" && git np "$3"; } >/dev/null; then fail "tree $rf"; fi
	git nr a >/dev/null || fail "nr a"
	case_commit a.py 'A = 1' "feat: add a"
	git push -q origin "$rf/a" 2>/dev/null || fail "push a"
	git integra --keep -m "feat: integrate a" -m "why a" >/dev/null 2>&1 </dev/null || fail "integra a"
	QUALITY_SKIP_PARENT_CHECK=1 git push -q --force-with-lease origin "$rf/a" 2>/dev/null || fail "repush a"
	git checkout -q "$rf/ORIGINAL"
	QUALITY_SKIP_PARENT_CHECK=1 git push -q origin "$rf/ORIGINAL" 2>/dev/null || fail "push ORIGINAL"
	git fetch -q origin
}

# case_publish_tree VERSION: a fresh squash sandbox with the version tree VERSION created
# (git np) and VERSION/ORIGINAL pushed to origin; VERSION/ORIGINAL is checked out.
# Arguments: $1 version. Errors: exits 1 through fail when a step does not work.
case_publish_tree() {
	case_sandbox squash
	git np "$1" >/dev/null || fail "tree $1"
	git push -q origin "$1/ORIGINAL" 2>/dev/null || fail "push of the tree $1"
}

# case_testing_tree [PUSH]: in the current case repo, with F (the OT folder), ORIG ($F/ORIGINAL)
# and TST ($F/TESTING) set by the case, build an ORIGINAL with a shared file, a source branch
# $F/a with one commit, the TESTING branch made by 'git testing crear' and one commit of its
# own (t1.txt) on it; TESTING is left checked out. With PUSH (the word "push") the source is
# first merged into ORIGINAL and both are pushed to origin.
# Errors: exits 1 through fail when a step does not work.
case_testing_tree() {
	git checkout -q -b "$ORIG" develop
	case_commit shared.txt base "chore: shared file"
	git checkout -q -b "$F/a" "$ORIG"
	case_commit a.txt a "feat: a"
	git testing crear "$F/a" >/dev/null || fail "crear failed"
	if [ "${1:-}" = push ]; then
		git checkout -q "$ORIG"
		git merge -q --ff-only "$F/a" || fail "ff of ORIGINAL to a"
		git push -q origin "$ORIG" "$F/a" 2>/dev/null || fail "push of ORIGINAL and a"
	fi
	git checkout -q "$TST"
	case_commit t1.txt t1 "feat: t1"
}

# case_release_version VERSION OT FILE [TEXT]: a version tree with one OT that adds FILE (content
# TEXT, default x), integrated and released, then the version released. When the function
# case_release_hook is defined it runs after the OT commit, before the integration.
# Arguments: version, OT, file name, optional text. Returns: 0; fails the case with the step name.
case_release_version() {
	local v="$1" ot="$2" file="$3"
	git checkout -q develop
	git np "$v" >/dev/null || fail "tree $v"
	git push -q origin "$v/ORIGINAL" 2>/dev/null || fail "tree $v"
	git np "$ot" >/dev/null || fail "OT $v/$ot"
	git nr work >/dev/null || fail "OT $v/$ot"
	printf '%s\n' "${4:-x}" >"$file"
	git add "$file"
	git commit -q -m "feat: add $file" || fail "commit $file"
	if declare -F case_release_hook >/dev/null; then case_release_hook; fi
	git integra --yes -m "feat($ot): add $file" >/dev/null 2>&1 || fail "integra $v/$ot"
	git push -q origin "$v/$ot/ORIGINAL" 2>/dev/null || true
	git release --yes >/dev/null 2>&1 || fail "OT release $v/$ot"
	git checkout -q develop
	git release --version "$v" --yes >/dev/null 2>&1 || fail "version release $v"
}

# case_tag_of VERSION: the release tag git release put on VERSION/RELEASE.
# Arguments: the version. Output: the tag, no newline (nothing when none). Returns: 0.
case_tag_of() {
	local t
	for t in $(git tag --points-at "$1/RELEASE"); do
		printf '%s' "$t"
		return 0
	done
}

# serve METHOD PATH JSON: store the fake gh's answer for METHOD PATH under $FAKE_GH/resp.
serve() { printf '%s' "$3" >"$FAKE_GH/resp/${1}_$(printf '%s' "$2" | tr '/?&=:' '_____')"; }

# case_serve_new_pr VERSION NUMBER: the fake gh has no open pull request of VERSION/RELEASE into
# develop and answers the next creation with pull request NUMBER.
case_serve_new_pr() {
	serve GET "repos/o/r/pulls?state=open&head=o:$1/RELEASE&base=develop" '[]'
	serve POST 'repos/o/r/pulls' "{\"number\": $2, \"html_url\": \"https://github.com/o/r/pull/$2\"}"
}

# case_isolate: point GIT_CONFIG_GLOBAL (emptied) and HOME (created) at files under $T, so a case
# never reads or writes the real global configuration. Exports both.
case_isolate() {
	export GIT_CONFIG_GLOBAL="$T/gitconfig" HOME="$T/home"
	: >"$GIT_CONFIG_GLOBAL"
	mkdir -p "$HOME"
}

# case_repo DIR [GIT_INIT_ARG...]: git init DIR with those arguments, cd into it and set the test
# identity. No suite is installed. Errors: exits 1 through fail when a step does not work.
case_repo() {
	local dir="$1"
	shift
	git init -q "$@" "$dir" || fail "case_repo: git init $dir"
	cd "$dir" || fail "cannot enter $dir"
	git config user.email t@example.com
	git config user.name tester
}

# case_forge_fixture NAME [GIT_INIT_ARG...]: the standalone fixture of the forge cases: a new temp
# dir T (removed on exit), an isolated git configuration, the fake gh of case_pr_forge_setup and
# the repo $T/NAME (cd into it). Errors: exits 1 through fail when a step does not work.
case_forge_fixture() {
	local name="$1"
	shift
	T="$(mktemp -d)" || fail "case_forge_fixture: mktemp"
	trap 'rm -rf "$T"' EXIT
	case_isolate
	case_pr_forge_setup
	case_repo "$T/$name" "$@"
}

# run_check REF BEFORE AFTER: run the history check of $CLI in the current repo; sets OUT (stdout
# and stderr) and RC (its exit code).
run_check() {
	# shellcheck disable=SC2034 # OUT and RC are read by the calling case
	OUT="$(bash "$CLI" history --ref "$1" --before "$2" --after "$3" 2>&1)" && RC=0 || RC=$?
}

# case_history_fixture: the fixture of the history check cases: sets CLI, drops the inherited
# suite variables and makes the repo $T/r (branch develop, one root commit), then cd into it.
# Errors: exits 1 through fail when a step does not work.
case_history_fixture() {
	CLI="$SUITE/scripts/ci-flow-check.sh"
	unset QUALITY_SUITE_DIR QS_POLICY_LOADED
	case_repo "$T/r" -b develop
	git commit -q --allow-empty -m "chore: root" || fail "case_history_fixture: root commit"
}

# case_messages_fixture: the fixture of the message check cases: exports QUALITY_SUITE_DIR, sets
# CLI and makes the repo $T/r (branch main, one root commit made without hooks), then cd into it.
# Errors: exits 1 through fail when a step does not work.
case_messages_fixture() {
	export QUALITY_SUITE_DIR="$SUITE"
	CLI="$SUITE/scripts/ci-flow-check.sh"
	case_repo "$T/r" -b main
	git commit -q --allow-empty -m "chore: root" --no-verify || fail "case_messages_fixture: root commit"
}

# case_pr_release_fixture VERSION: the fixture of the end to end pull request cases: the tree
# VERSION with OT 100 (one feature) integrated, the OT and the version released, develop checked
# out with branches.delivery = pr and FORGE_URL exported as a GitHub origin. Call
# case_pr_forge_setup wrapper first. Errors: exits 1 through fail when a step does not work.
case_pr_release_fixture() {
	case_publish_tree "$1"
	if ! { git np 100 >/dev/null && git push -q origin "$1/100/ORIGINAL" 2>/dev/null; }; then fail "OT 100"; fi
	git nr work >/dev/null || fail "nr work"
	case_commit feature.txt f "feat: add feature"
	git integra --yes -m "feat(feature): add the feature" >/dev/null 2>&1 || fail "integra"
	git push -q origin "$1/100/ORIGINAL" 2>/dev/null || fail "push OT ORIGINAL"
	git release --yes >/dev/null 2>&1 || fail "OT release"
	git release --version "$1" --yes >/dev/null 2>&1 || fail "version release"
	git checkout -q develop
	case_set_branch delivery pr
	# why: FORGE_URL is the origin the forge layer sees (case_pr_forge_setup wraps git for it)
	export FORGE_URL=git@github.com:o/r.git
}

# case_isolated FILE: run one case file with a temp folder, a home, a git config and a fake docker
# state of its own under $T, so that several cases can run at once. Prints one line with the time
# and, when the case fails, its log. Returns the status of the case.
case_isolated() {
	local name start=$SECONDS rc=0 own
	name="$(basename "$1")"
	own="$T/cases/$name"
	mkdir -p "$own/home" "$own/bin"
	ln -s "$SUITE/tests/hooks/fake-docker" "$own/bin/docker"
	: >"$own/gitconfig"
	T="$own" HOME="$own/home" QS_HOME="$own/qs-home" GIT_CONFIG_GLOBAL="$own/gitconfig" \
		FAKE_DOCKER_DIR="$own/docker" PATH="$own/bin:$PATH" \
		bash "$1" </dev/null >"$own.log" 2>&1 || rc=$?
	if [ "$rc" = 0 ]; then
		echo "ok   case $name ($((SECONDS - start)) s)"
	else
		cat "$own.log"
		echo "FAIL: case $name ($((SECONDS - start)) s)"
	fi
	return "$rc"
}

# run_cases DIR: run the DIR/*.sh of this part (HOOK_PART=N/TOTAL, default 1/1) in name order, each
# as its own bash process. With HOOK_JOBS=1 (default) it stops at the first failing case; with more
# jobs the cases run at once, isolated, and every failing one is reported. Prints "FAIL: case
# <name>" and exits 1 on a failure. An empty or missing DIR is fine. Returns 0 when every case passed.
run_cases() {
	local dir="$1" f i=0 part="${HOOK_PART:-1/1}" files=()
	[ -d "$dir" ] || return 0
	for f in "$dir"/*.sh; do
		[ -e "$f" ] || continue
		i=$((i + 1))
		[ $((i % ${part#*/})) = $((${part%/*} % ${part#*/})) ] || continue
		files+=("$f")
	done
	[ "${#files[@]}" -gt 0 ] || return 0
	if [ "${HOOK_JOBS:-1}" -gt 1 ]; then
		export -f case_isolated
		# shellcheck disable=SC2016 # why: $1 belongs to the child shell
		printf '%s\0' "${files[@]}" | xargs -0 -P "$HOOK_JOBS" -I {} bash -c 'case_isolated "$1"' _ {} ||
			fail "at least one case failed"
		return 0
	fi
	for f in "${files[@]}"; do
		echo "case $(basename "$f")"
		bash "$f" || fail "case $(basename "$f")"
	done
	return 0
}
