#!/usr/bin/env bash
# git combinar for a joint release: a version contained in another one is found and proven (also
# when not declared), --contenida without proof is refused, conflicts are named beforehand, a stop
# is resumed or dropped, a tag off the tip is announced and the target may be a combined version.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
CASE_NAME=combine_joint
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

# ot_on_branch VERSION OT FILE TEXT: an OT of the checked out VERSION/ORIGINAL that sets FILE to
# TEXT. Fails with the step name.
ot_on_branch() {
	git np "$2" >/dev/null && git nr work >/dev/null || fail "OT $1/$2"
	printf '%s\n' "$4" >"$3"
	git add "$3"
	git commit -q -m "feat: set $3 in $2" || fail "commit $3 of $1"
	git integra --yes -m "feat($2): set $3" >/dev/null 2>&1 || fail "integra $1/$2"
	git push -q origin "$1/$2/ORIGINAL" 2>/dev/null || true
}

# release_tree VERSION OT: the OT release of VERSION/OT and then the version release.
release_tree() {
	git checkout -q "$1/$2/ORIGINAL" || fail "checkout $1/$2"
	git release --yes >/dev/null 2>&1 || fail "OT release $1/$2"
	git checkout -q develop
	git release --version "$1" --yes >/dev/null 2>&1 || fail "version release $1"
}

# stacked: a sandbox where 9.1.0 was born from the work of the unreleased 9.0.0 (no commit of the
# two RELEASE branches is shared), changed it, and 9.2.0 is independent.
stacked() {
	case_sandbox squash
	git np 9.0.0 >/dev/null && git push -q origin 9.0.0/ORIGINAL 2>/dev/null || fail "tree 9.0.0"
	ot_on_branch 9.0.0 500 p.txt 'P one'
	git branch 9.1.0/ORIGINAL 9.0.0/500/ORIGINAL
	git push -q origin 9.1.0/ORIGINAL 2>/dev/null || fail "tree 9.1.0"
	git checkout -q 9.1.0/ORIGINAL
	ot_on_branch 9.1.0 501 p.txt 'P one and two'
	release_tree 9.0.0 500
	release_tree 9.1.0 501
	case_release_version 9.2.0 502 q.txt Q
	git checkout -q develop
}

# combine_state: every local ref and every ref of origin.
combine_state() {
	git for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags
	git ls-remote origin
}

WT=.git/quality-suite/combine-wt

# --- J1: a contained version that nobody declared is found: no conflict, not applied twice ------
stacked
out="$(git combinar --incluir 9.0.0,9.1.0,9.2.0 --version 9.3.0 --yes 2>&1)" || fail "J1: combinar: $out"
[ "$(git show 9.3.0/RELEASE:p.txt)" = 'P one and two' ] && [ "$(git show 9.3.0/RELEASE:q.txt)" = Q ] &&
	grep -q '9.0.0/RELEASE: already contained in 9.1.0/RELEASE' <<<"$out" &&
	[ "$(git log --format=%s --grep='^chore(combine)' develop..9.3.0/RELEASE | wc -l)" = 2 ] &&
	ok "J1: the undeclared contained version is not squashed again" || fail "J1: $out"

# --- J2: a later fix of the contained version: --contenida is refused and names the commit ------
stacked
git checkout -q 9.0.0/RELEASE
case_commit r.txt 'late fix' "fix: late fix of 9.0.0"
git checkout -q develop
before="$(combine_state)"
rc=0
out="$(git combinar --incluir 9.0.0,9.1.0 --contenida 9.0.0 --version 9.3.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'contenida refused' <<<"$out" && grep -q 'fix: late fix of 9.0.0' <<<"$out" &&
	[ "$(combine_state)" = "$before" ] && [ ! -e "$WT" ] &&
	ok "J2: --contenida without proof is refused, naming the missing commit" || fail "J2: rc=$rc $out"
rc=0
out="$(git combinar --incluir 9.0.0,9.1.0 --contenida 7.7.7 --version 9.3.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'not among the chosen' <<<"$out" &&
	ok "J2: --contenida of a version that is not chosen is refused" || fail "J2b: rc=$rc $out"

# --- J3: conflicts are named first; the run stops, continues with the same command, or is dropped
case_sandbox squash
case_release_version 8.0.0 800 p.txt A
case_release_version 8.1.0 801 p.txt B
case_release_version 8.2.0 802 r.txt R1
case_release_version 8.3.0 803 r.txt R2
git checkout -q develop
before="$(combine_state)"
cmd=(git combinar --incluir "8.0.0,8.1.0,8.2.0,8.3.0" --version 8.4.0 --yes)
rc=0
out="$("${cmd[@]}" 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -qx '  conflict: 8.0.0, 8.1.0, p.txt' <<<"$out" && grep -qx '  conflict: 8.2.0, 8.3.0, r.txt' <<<"$out" &&
	ok "J3: every conflict is named before the question is answered" || fail "J3: rc=$rc $out"
grep -q 'combine-wt' <<<"$out" && grep -qx '    p.txt' <<<"$out" && [ -e "$WT/p.txt" ] && [ "$(combine_state)" = "$before" ] &&
	[ -z "$(git status --porcelain)" ] && [ "$(git branch --show-current)" = develop ] &&
	ok "J3: the stop keeps the folder and prints the files; branches, origin and work tree unchanged" || fail "J3 stop: $out"
rc=0
out="$("${cmd[@]}" 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'not solved yet' <<<"$out" && [ -e "$WT/p.txt" ] &&
	ok "J3: running again without solving stops again" || fail "J3 again: rc=$rc $out"
git -C "$WT" add p.txt
rc=0
out="$("${cmd[@]}" 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'not solved yet' <<<"$out" &&
	ok "J3: a file added with its conflict markers is refused" || fail "J3 markers: rc=$rc $out"
printf 'AB\n' >"$WT/p.txt"
git -C "$WT" add p.txt
rc=0
out="$(git combinar --incluir 8.0.0,8.1.0,8.2.0 --version 8.4.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'holds your work' <<<"$out" && [ "$(cat "$WT/p.txt")" = AB ] &&
	ok "J3: another plan does not overwrite what was solved" || fail "J3 other plan: rc=$rc $out"
rc=0
out="$("${cmd[@]}" 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -qx '    r.txt' <<<"$out" && [ "$(combine_state)" = "$before" ] &&
	ok "J3: it goes on with the next version and stops at the second conflict" || fail "J3 second: rc=$rc $out"
printf 'R12\n' >"$WT/r.txt"
git -C "$WT" add r.txt
out="$("${cmd[@]}" 2>&1)" || fail "J3: resume: $out"
[ "$(git show 8.4.0/RELEASE:p.txt)" = AB ] && [ "$(git show 8.4.0/RELEASE:r.txt)" = R12 ] &&
	[ "$(git log --format=%s --grep='^chore(combine)' develop..8.4.0/RELEASE | wc -l)" = 4 ] &&
	[ ! -e "$WT" ] && [ ! -e .git/quality-suite/combine-state ] && [ "$(git worktree list | wc -l)" = 1 ] &&
	ok "J3: the same command finishes with both resolutions and removes the folder" || fail "J3 end: $out"

case_sandbox squash
case_release_version 8.0.0 800 p.txt A
case_release_version 8.1.0 801 p.txt B
git checkout -q develop
before="$(combine_state)"
git combinar --incluir 8.0.0,8.1.0 --version 8.4.0 --yes >/dev/null 2>&1 && fail "J4: no stop"
out="$(git combinar --abortar 2>&1)" || fail "J4: abortar: $out"
[ ! -e "$WT" ] && [ ! -e .git/quality-suite/combine-state ] && [ "$(git worktree list | wc -l)" = 1 ] &&
	[ "$(combine_state)" = "$before" ] && ok "J4: --abortar drops the temporary work" || fail "J4: $out"

# --- J5: a tag that is not on the tip is announced, not silently left out ------------------------
case_sandbox squash
case_release_version 7.0.0 700 a.txt A
case_release_version 7.1.0 701 b.txt B
git checkout -q 7.0.0/RELEASE
case_commit note.txt 'edited by hand' "docs: edit the release"
git checkout -q develop
out="$(git combinar --incluir 7.0.0,7.1.0 --version 7.2.0 --yes 2>&1)" || fail "J5: combinar: $out"
grep -q 'WARN: tag 7.0.0 is not on the tip of 7.0.0/RELEASE' <<<"$out" && ! git ls-remote --tags origin | grep -q 'refs/tags/7.0.0$' &&
	ok "J5: a tag off the tip is announced" || fail "J5: $out"

# --- J6: the target may be a combined version: its old tag is never pushed -----------------------
case_sandbox squash
case_release_version 6.0.0 600 a.txt A
case_release_version 6.1.0 601 b.txt B
git checkout -q develop
old="$(git rev-parse '6.1.0^{commit}')"
case_set_branch delivery pr
rc=0
out="$(git combinar --incluir 6.0.0,6.1.0 --version 6.1.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'delivery pr' <<<"$out" && [ ! -e "$WT" ] &&
	ok "J6: squash plus pr with a combined number is refused before starting" || fail "J6 pr: rc=$rc $out"
case_set_branch delivery push
out="$(git combinar --incluir 6.0.0,6.1.0 --version 6.1.0 --yes 2>&1)" || fail "J6: combinar: $out"
! git ls-remote --tags origin | grep -q 'refs/tags/6.1.0$' && ! git rev-parse -q --verify refs/tags/6.1.0 >/dev/null &&
	git ls-remote --tags origin | grep -q 'refs/tags/6.0.0$' &&
	[ "$(git rev-parse unmerged/6.1.0/RELEASE)" = "$old" ] &&
	ok "J6: the old tag of the target number is not pushed; its commit stays archived" || fail "J6: $out"
out="$(git publicar --version 6.1.0 --yes 2>&1)" || fail "J6: publicar: $out"
[ "$(git show develop:a.txt)$(git show develop:b.txt)" = AB ] && git merge-base --is-ancestor '6.1.0^{commit}' develop &&
	[ "$(git show develop:CHANGELOG.md | grep -c '^## \[\{0,1\}6\.1\.0')" = 1 ] &&
	ok "J6: the combined 6.1.0 is published with its own tag and one section" || fail "J6 publicar: $out"
rc=0
case_release_version 6.2.0 602 c.txt C
case_release_version 6.3.0 603 d.txt D
git checkout -q develop
out="$(git combinar --incluir 6.2.0,6.3.0 --version 6.1.0 --yes 2>&1)" || rc=$?
[ "$rc" != 0 ] && grep -q 'already on origin' <<<"$out" &&
	ok "J6: a number whose tag is on origin is refused" || fail "J6 published: rc=$rc $out"
