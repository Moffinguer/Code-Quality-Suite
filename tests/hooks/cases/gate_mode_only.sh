#!/usr/bin/env bash
# Cases of the gate with mode-only changes: a commit that only sets the executable bit is not judged
# for the content of the file, and a content change of the same file still is.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_fresh_tree 9.6.0 100 RF1
git nr modes >/dev/null || fail "final branch"

# a file with an old finding, put in the history without the gate
printf 'def broken(:\n  pass\n' >old.py
git add old.py
git -c core.hooksPath=/dev/null commit -q -m "feat: old broken file" || fail "fixture commit"
git -c core.hooksPath=/dev/null push -q origin HEAD 2>/dev/null || fail "fixture push"

git update-index --chmod=+x old.py
out="$(git commit -m "fix: make it executable" 2>&1)" || fail "a mode-only commit was refused: $out"
case "$(git ls-tree HEAD old.py)" in 100755*) ok "mode-only commit accepted, the mode is in" ;; *) fail "mode not committed" ;; esac
git push -q origin HEAD 2>/dev/null && ok "mode-only push accepted" || fail "mode-only push refused"

# mode and content together: judged
printf 'def broken(:\n  pass\n  x = 1\n' >old.py
git add old.py
git update-index --chmod=-x old.py
if git commit -q -m "fix: mode and content" 2>/dev/null; then fail "a broken content change was committed"; fi
ok "a content change is still judged"
