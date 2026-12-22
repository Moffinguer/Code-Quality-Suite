#!/usr/bin/env bash
# Case ci_tags_release: scripts/flow-check/tags.sh, TC1 (release tag rules) on a throwaway repo.
# Standalone: bash tests/hooks/cases/ci_tags_release.sh   (also run by tests/hooks/run.sh)
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
SUITE="$(cd "$(dirname "$0")/../../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
CASE_NAME=ci_tags_release
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

CLI="$SUITE/scripts/ci-flow-check.sh"
git init -q -b main "$T/r"
cd "$T/r"
git config user.email t@example.com
git config user.name tester
echo 1.0.0 >VERSION
printf '# Changelog\n\n## [1.0.0] - 2026-01-01\n- x\n' >CHANGELOG.md
printf '<!-- qs:version -->[![version 1.0.0](https://img.shields.io/badge/version-1.0.0-blue)](CHANGELOG.md)<!-- /qs:version -->\n' >README.md
git add -A
# why: commit-tree runs no hook; the suite installed by earlier cases would judge this fixture
c="$(git commit-tree "$(git write-tree)" -m "chore(release): 1.0.0")" || fail "release commit"
git update-ref refs/heads/main "$c"
export QS_BR_TAG='{version}'

git tag -a 1.0.0 -m "Release 1.0.0"
out="$(bash "$CLI" tags --ref refs/tags/1.0.0 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "good annotated tag passes" || fail "good tag rc=$rc out=$out"
bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags.sh"; fc_tags_local refs/tags/1.0.0 "" ""; fc_status' _ "$SUITE" &&
	ok "local entry passes a good tag" || fail "local good tag"

git tag 1.0.1
out="$(bash "$CLI" tags --ref refs/tags/1.0.1 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "lightweight" <<<"$out" && grep -q "VERSION is '1.0.0'" <<<"$out" &&
	grep -q "no '## 1.0.1' section" <<<"$out" && grep -q "badge does not show 1.0.1" <<<"$out" &&
	ok "lightweight, VERSION, CHANGELOG and badge reported" || fail "lightweight tag rc=$rc out=$out"

git tag -a release-one -m x
out="$(bash "$CLI" tags --ref refs/tags/release-one 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "does not match branches.tag" <<<"$out" && ok "bad name reported" ||
	fail "bad name rc=$rc out=$out"

git tag -a v1.0.0 -m x
out="$(bash "$CLI" tags --ref refs/tags/v1.0.0 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && ok "hand-named vX.Y.Z tag accepted" || fail "v tag rc=$rc out=$out"
git tag -a 1.0.0-acme -m x
out="$(QS_BR_TAG='{version}-{ot}' bash "$CLI" tags --ref refs/tags/1.0.0-acme 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && ok "non-default template honoured" || fail "template rc=$rc out=$out"
out="$(QS_BR_TAG='{version}-{ot}' bash "$CLI" tags --ref refs/tags/1.0.0 2>&1)" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q "does not match branches.tag" <<<"$out" && ok "plain name refused by that template" ||
	fail "template mismatch rc=$rc out=$out"

git tag -a ot/1.0.0/x -m x
# why: the CLI also runs the tags-refs part, which refuses ot/ tags; tags.sh alone ignores them
out="$(bash -c '. "$1/scripts/flow-check-lib.sh"; . "$1/scripts/flow-check/tags.sh"; fc_tags_local refs/tags/ot/1.0.0/x "" ""; fc_status' _ "$SUITE" 2>&1)" && rc=0 || rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "ot/ tags left to tags-refs" || fail "ot tag rc=$rc out=$out"
bash "$CLI" tags --ref refs/heads/main >/dev/null 2>&1 && ok "branch refs ignored" || fail "branch ref"
