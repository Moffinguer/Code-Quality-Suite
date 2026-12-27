#!/usr/bin/env bash
# Cases of the branch types with their own base (BUG, FEAT, EXPERIMENTAL, REPRO, HOTFIX, BACKPORT,
# SNAPSHOT, BETA): names, parents, the trailer 'Base:', git subir, git integra, the hooks and the
# version release. Their commands have their own cases; here the branches are made with plain git.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

# val EXPR EXPECTED: the output of a library expression must be EXPECTED.
# Arguments: $1 shell code, $2 text. Returns: 0; fails the case otherwise.
val() {
	local got
	got="$(case_flow_eval "$1" 2>&1)" || true
	[ "$got" = "$2" ] || fail "$1: '$got' (expected '$2')"
}

# rama EXPR: run shell code with every module of git-rama.sh loaded.
# Arguments: $1 shell code. Returns: its status.
rama() {
	sed '/^case "\$CMD" in/,$d' "$SUITE/scripts/git-rama.sh" | sed "s#^DIR=.*#DIR='$SUITE/scripts'#" >"$T/rama-lib.sh"
	bash -c ". '$T/rama-lib.sh'; $1"
}

# commit FILE SUBJECT [BODY]: commit a new line in FILE on the current branch.
# Arguments: see above. Returns: the status of git commit.
commit() {
	mkdir -p "$(dirname "$1")"
	echo "$2" >>"$1"
	git add "$1"
	git commit -q -m "$2" ${3:+-m "$3"}
}

# to_origin REF...: put refs on origin as if someone else had, so the rules for main do not judge it.
# Arguments: branch or tag refs (refs/...). Returns: 0; fails the case otherwise.
to_origin() {
	local r
	for r in "$@"; do git --git-dir="$CASE_REPO.git" fetch -q "$CASE_REPO" "+$r:$r" || fail "fixture: $r on origin"; done
	git fetch -q origin
}

# --- T2 names
for b in FEAT_login FEAT_login/ORIGINAL FEAT_login/a FEAT_login/a/ORIGINAL FEAT_login/a/b FEAT_login/TESTS FEAT_login/CHECKPOINT-a \
	FEAT_login/a/ATTEMPT-1 BUG_123 EXPERIMENTAL_x REPRO_123 9.2.0/HOTFIX 9.2.0/BACKPORT 9.2.0/SNAPSHOT 9.2.0/BETA-2 \
	9.2.0/x/feat_login 9.2.0/x/FEAT_login 9.2.0/x/bug_1/y 9.2.0-beta.1/ORIGINAL; do
	case_flow_eval "valid_branch_name '$b'" >/dev/null 2>&1 || fail "refused but valid: $b"
done
for b in feat_login FEAT_ FEAT_a-b FEAT_a_b FEAT_release FEAT_docs FEAT-login FEAT REPRO_1/a FEAT_x/DOCS FEAT_x/HOTFIX \
	9.2.0/HOTFIX/ORIGINAL 9.2.0/x/HOTFIX 9.2.0/hotfix 9.2.0/SNAPSHOT/a 9.2.0/BETA-a 9.2.0/x/beta-1; do
	! case_flow_eval "valid_branch_name '$b'" >/dev/null 2>&1 || fail "accepted but invalid: $b"
done
ok "T2: a root type is reserved only as the first segment, with a valid OT as its name"
val "special_kind FEAT_x/a" FEAT
val "special_kind FEAT_x/TESTS" TESTS
val "special_kind FEAT_x/CHECKPOINT-a" CHECKPOINT
val "special_kind 9.2.0/x/feat_login" ""
val "special_root FEAT_x/a/b" FEAT_x
val "special_root 9.2.0/x/feat_login" ""
ok "T1: special_kind and special_root of the new types"
for t in HOTFIX BACKPORT BUG FEAT EXPERIMENTAL REPRO SNAPSHOT BETA; do
	val "QS_SP_NAMES=\"\${QS_SP_NAMES/ $t/}\"; special_segment_type ${t}_1 first; special_segment_type $t first; special_segment_type $t-1 first" ""
done
val "QS_SP_NAMES=MIGRATION; valid_branch_name FEAT_x >/dev/null || echo no" no
ok "T1: a disabled type reserves nothing"

# --- T3 parents without a trailer
val "parent_branch FEAT_x" develop
val "parent_branch BUG_1/ORIGINAL" develop
val "parent_branch EXPERIMENTAL_x" develop
val "parent_branch FEAT_x/a" FEAT_x/ORIGINAL
val "parent_branch FEAT_x/a/ORIGINAL" FEAT_x/ORIGINAL
val "parent_branch FEAT_x/CHECKPOINT-a" FEAT_x/a
val "parent_branch REPRO_1" ""
val "parent_branch 9.2.0/HOTFIX" 9.2.0/ORIGINAL
val "parent_branch 9.2.0/ORIGINAL" develop
val "parent_branch 9.2.0/RELEASE" develop
ok "T3: parents of the loose branches and of the types inside a version"

# --- T3, T4 the trailer 'Base:'
git branch main develop
git tag 0.9.0 develop
to_origin refs/heads/main refs/tags/0.9.0
commit dev.txt "feat(dev): only in develop" || fail "develop ahead of main"
to_origin refs/heads/develop
git branch -q 1.0.1/ORIGINAL main
git branch -q 0.9.1/ORIGINAL 0.9.0
rama "version_commit 1.0.1/ORIGINAL 1.0.1 main; version_commit 0.9.1/ORIGINAL 0.9.1 0.9.0" >/dev/null 2>&1 || fail "version_commit with a base"
[ "$(git log -1 --format='%s|%(trailers:key=Base,valueonly,separator=)' 1.0.1/ORIGINAL)" = "chore(version): 1.0.1|main" ] &&
	[ "$(git show 1.0.1/ORIGINAL:VERSION)" = 1.0.1 ] && ok "T4: the version commit records its base" || fail "T4: $(git log -1 --format=%B 1.0.1/ORIGINAL)"
val "version_base 1.0.1" main
val "version_base 0.9.1" 0.9.0
val "parent_branch 1.0.1/ORIGINAL" main
val "parent_branch 1.0.1/RELEASE" main
val "parent_branch 0.9.1/ORIGINAL" ""
val "tree_base 0.9.1/BACKPORT" 0.9.0
git push -q origin 1.0.1/ORIGINAL 0.9.1/ORIGINAL 2>/dev/null || fail "push the versions"
git branch -q -m 1.0.1/ORIGINAL kept && val "parent_branch 1.0.1/ORIGINAL" main && git branch -q -m kept 1.0.1/ORIGINAL
ok "T3, T4: a version follows its base, also from origin alone"

# --- T3+, T4+ the RELEASE and the version commit
git branch -q 1.0.7/RELEASE main
rama "version_commit 1.0.7/RELEASE 1.0.7 main" >/dev/null 2>&1
rama "sha=\$(git commit-tree 1.0.7/RELEASE^{tree} -p 1.0.7/RELEASE -m 'chore(version): 1.0.7'); git update-ref refs/heads/1.0.7/RELEASE \$sha"
val "parent_branch 1.0.7/RELEASE" main
git branch -q 0.9.7/RELEASE 0.9.0
rama "version_commit 0.9.7/RELEASE 0.9.7 0.9.0" >/dev/null 2>&1
val "parent_branch 0.9.7/RELEASE" ""
ok "T3+: a RELEASE has the parent of its version, also when only the RELEASE is left"
git branch -q 1.0.8/ORIGINAL 1.0.7/RELEASE
before="$(git rev-parse 1.0.8/ORIGINAL)"
rama "version_commit 1.0.8/ORIGINAL 1.0.8" >/dev/null 2>&1
val "version_base 1.0.8" ""
val "parent_branch 1.0.8/ORIGINAL" develop
git update-ref refs/heads/1.0.8/ORIGINAL "$before"
rama "QS_BR_VERSION_FILE='' QS_BR_POM=off; version_commit 1.0.8/ORIGINAL 1.0.8 main" >/dev/null 2>&1
[ "$(git rev-parse 1.0.8/ORIGINAL^)" = "$before" ] && [ "$(git rev-parse '1.0.8/ORIGINAL^{tree}')" = "$(git rev-parse "$before^{tree}")" ] ||
	fail "T4+: no empty version commit"
val "version_base 1.0.8" main
git update-ref refs/heads/1.0.8/ORIGINAL "$(git commit-tree "$before^{tree}" -p "$before" -m "feat(x): not a version commit" -m "Base: main")"
val "version_base 1.0.8" ""
ok "T4+: the version commit is written even when empty, and only its own trailer counts"
git branch -q -D 1.0.7/RELEASE 0.9.7/RELEASE 1.0.8/ORIGINAL
[ "$(rama "next_patch 0.9.0; next_patch 1.0.1")" = "0.9.2"$'\n'"1.0.2" ] && ok "next_patch skips the versions in use" || fail "next_patch: $(rama "next_patch 0.9.0")"

# --- T4 the release checks
chk='REL_ERRORS=(); rel_tip_and_base'
[ "$(rama "$chk 1.0.1/ORIGINAL; echo \$REL_BASE_NAME \${#REL_ERRORS[@]}")" = "main 0" ] &&
	[ "$(rama "$chk 0.9.1/ORIGINAL; echo \$REL_BASE_NAME \${#REL_ERRORS[@]}")" = "0.9.0 0" ] &&
	ok "T4: the release checks compare with the base, not with develop" || fail "T4: rel_tip_and_base"
git checkout -q main
commit main.txt "fix(main): moved" || fail "commit on main"
out="$(rama "$chk 1.0.1/ORIGINAL; echo \"\${REL_ERRORS[*]}\"")"
grep -q "main has 1 commit(s) that 1.0.1/ORIGINAL lacks" <<<"$out" && ok "T4: a base that moved is reported" || fail "T4: $out"

# --- T3 git subir on a version born from main and on one born from a tag
to_origin refs/heads/main
git checkout -q 1.0.1/ORIGINAL
out="$(git subir 2>&1)" || fail "T3: subir of 1.0.1: $out"
git merge-base --is-ancestor main 1.0.1/ORIGINAL && ! git merge-base --is-ancestor develop 1.0.1/ORIGINAL &&
	ok "T3: git subir brings main, not develop, into a version born from main" || fail "T3: subir of 1.0.1: $out"
git checkout -q 0.9.1/ORIGINAL
before="$(git rev-parse HEAD)"
git subir >/dev/null 2>&1 && [ "$(git rev-parse HEAD)" = "$before" ] && ok "T3: git subir merges nothing into a version born from a tag" || fail "T3: subir of 0.9.1"
git checkout -q -b 0.9.1/RELEASE
out="$(git subir 2>&1)" && [ "$(git rev-parse 0.9.1/RELEASE)" = "$before" ] && [ "$(git rev-parse origin/0.9.1/RELEASE)" = "$before" ] ||
	fail "T3+: subir of 0.9.1/RELEASE: $out"
git checkout -q -b 1.0.1/RELEASE 1.0.1/ORIGINAL
commit rel.txt "docs(rel): review" || fail "commit on 1.0.1/RELEASE"
git push -q -u origin 1.0.1/RELEASE 2>/dev/null || fail "push of 1.0.1/RELEASE"
git checkout -q main
commit main2.txt "fix(main): moved again" || fail "second commit on main"
to_origin refs/heads/main
git checkout -q 1.0.1/RELEASE
out="$(git subir 2>&1)" || fail "T3+: subir of 1.0.1/RELEASE: $out"
git merge-base --is-ancestor main 1.0.1/RELEASE && ! git merge-base --is-ancestor develop 1.0.1/RELEASE &&
	ok "T3+: git subir on a RELEASE follows main or nothing, never develop" || fail "T3+: subir of 1.0.1/RELEASE: $out"

# --- T3 git subir and the hooks on loose branches
git checkout -q -b FEAT_login --no-track develop
commit f.txt "feat(login): add login" || fail "commit on FEAT_login"
git push -q -u origin FEAT_login 2>/dev/null || fail "T3: push of FEAT_login"
git checkout -q develop
commit dev2.txt "feat(dev): develop moves" || fail "move develop"
to_origin refs/heads/develop
git checkout -q FEAT_login
commit g.txt "feat(login): more" || fail "second commit"
git push -q origin FEAT_login >/dev/null 2>&1 && fail "T3: a loose branch behind develop was pushed" || true
git subir >/dev/null 2>&1 && git merge-base --is-ancestor develop FEAT_login &&
	[ "$(git rev-parse FEAT_login)" = "$(git rev-parse origin/FEAT_login)" ] && ok "T3: subir and pre-push follow develop on a loose branch" || fail "T3: subir FEAT_login"
git checkout -q -b REPRO_7 --no-track 0.9.0
out="$(commit src.txt "test(x): not a test path" "Reproduces: 7" 2>&1)" && fail "REPRO took a path that is not a test"
grep -q "src.txt: not allowed on a REPRO branch" <<<"$out" || fail "REPRO path: $out"
git reset -q --hard
out="$(commit tests/x.txt "fix(x): a fix" "Reproduces: 7" 2>&1)" && fail "REPRO took a fix"
grep -q "type 'fix' is not allowed on a REPRO branch" <<<"$out" || fail "REPRO type: $out"
git reset -q --hard
out="$(commit tests/x.txt "test(x): show the bug" 2>&1)" && fail "REPRO took a commit without its trailer"
grep -q "missing trailer 'Reproduces:'" <<<"$out" || fail "REPRO trailer: $out"
git reset -q --hard
commit tests/x.txt "test(x): show the bug" "Reproduces: 7" || fail "commit on REPRO_7"
out="$(git subir 2>&1)" && [ "$(git rev-parse REPRO_7)" = "$(git rev-parse origin/REPRO_7)" ] &&
	! git merge-base --is-ancestor develop REPRO_7 && ok "T3: REPRO keeps its rules and subir only pushes it" || fail "T3: subir REPRO_7: $out"

# --- T5 git integra
git checkout -q FEAT_login
for b in FEAT_login FEAT_login/ORIGINAL; do
	[ "$(git branch --show-current)" = "$b" ] || git convertir-padre >/dev/null 2>&1 || fail "convertir-padre of FEAT_login"
	out="$(git integra --yes -m "feat(login): x" 2>&1)" && fail "T5: integra accepted $b"
	grep -q "git promover FEAT_login --version" <<<"$out" || fail "T5: $b: $out"
done
ok "T5: git integra refuses a loose branch and points to git promover"
git nr a >/dev/null 2>&1 || fail "nr below a loose branch"
git convertir-padre >/dev/null 2>&1 && git nr b >/dev/null 2>&1 || fail "a deeper level below a loose branch"
commit b.txt "feat(b): add b" || fail "commit on FEAT_login/a/b"
git integra --yes -m "feat(b): add b" >/dev/null 2>&1 && git push -q origin FEAT_login/a/ORIGINAL 2>/dev/null &&
	git integra --yes -m "feat(a): add a" >/dev/null 2>&1 && [ "$(git branch --show-current)" = FEAT_login/ORIGINAL ] &&
	[ "$(git log -1 --format=%s)" = "feat(a): add a" ] && [ "$(git log -1 --format=%P | wc -w)" -eq 1 ] &&
	ok "T5: its children integrate as in any tree" || fail "T5: children of FEAT_login"
git checkout -q develop
out="$(git merge --no-ff --no-edit FEAT_login/ORIGINAL 2>&1)" && fail "T5: a loose branch was merged into develop"
grep -q "git promover FEAT_login" <<<"$out" && ok "T5: pre-merge-commit refuses it into develop" || fail "T5: merge: $out"
git merge --abort 2>/dev/null || git reset -q --hard

# --- creation commands
out="$(git np FEAT_other 2>&1)" && fail "git np FEAT_other from develop"
grep -q "use 'git feat'" <<<"$out" || fail "git np FEAT_other: $out"
out="$(printf 'BUG_9/a\n' | git es 2>&1)" && fail "git es made a loose tree"
grep -q "use 'git bug'" <<<"$out" && ok "git np and git es send a loose name to its command" || fail "git es: $out"

# --- T6 the version release
V=2.0.0
git np "$V" >/dev/null 2>&1 && git np ot1 >/dev/null 2>&1 && git nr feat_login >/dev/null 2>&1 || fail "tree of $V"
commit t6.txt "feat(t6): add t6" || fail "commit on $V/ot1/feat_login"
git integra --yes -m "feat(t6): add t6" >/dev/null 2>&1 && git push -q origin "$V/ot1/ORIGINAL" 2>/dev/null || fail "integra in $V"
git release --ot "$V/ot1" --yes >/dev/null 2>&1 || fail "OT release of $V"
git branch "$V/SNAPSHOT" "$V/ot1/RELEASE"
git push -q origin "$V/SNAPSHOT" 2>/dev/null || fail "push of a SNAPSHOT with a changelog"
git branch "$V/BETA-1" "$V/ORIGINAL"
git branch -f "$V/SNAPSHOT" "$V/ORIGINAL"
git update-ref "refs/heads/$V/SNAPSHOT" "$(git commit-tree "$V/ORIGINAL^{tree}" -p "$V/ORIGINAL" -m "chore: regenerated")"
git checkout -q "$V/SNAPSHOT"
out="$(commit x.txt "feat(x): by hand" 2>&1)" && fail "a SNAPSHOT took a commit by hand"
grep -q "a SNAPSHOT branch takes no commits of its own" <<<"$out" || fail "SNAPSHOT commit: $out"
git reset -q --hard
out="$(git subir 2>&1)" && fail "git subir on a SNAPSHOT"
grep -q "git snapshot" <<<"$out" || fail "subir on a SNAPSHOT: $out"
git checkout -q FEAT_login/ORIGINAL
out="$(git rebase "$V/BETA-1" 2>&1)" && fail "a branch was rebased onto a BETA"
grep -q "is not a base for others" <<<"$out" || fail "rebase onto a BETA: $out"
ok "SNAPSHOT and BETA: written only by their command, and no base for others"
git checkout -q develop
out="$(git release --version "$V" --yes 2>&1)" || fail "T6: release of $V: $out"
for b in SNAPSHOT BETA-1; do
	grep -q "$V/$b: .* branch, will be deleted" <<<"$out" && grep -q "$V/$b, was at .*: git branch $V/$b" <<<"$out" || fail "T6: $b not reported: $out"
	[ -z "$(git for-each-ref "refs/**/$V/$b")$(git ls-remote origin "*$V/$b")" ] || fail "T6: $b is left"
done
ok "T6: a version release deletes SNAPSHOT and BETA, also one that diverged from origin"
