#!/usr/bin/env bash
# The commit types deps and security: accepted by default, refused by a project with its own list.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

git checkout -q -b work
case_commit a.txt a "deps: update requests"
case_commit b.txt b "security(api): check the token"
case_commit c.txt c "build(deps): bump x from 1 to 2"
ok "deps, security and build(deps) commits are accepted"

# why: the list is narrowed in place, so the rules file stays the one the suite wrote
python3 - <<'PY' || fail "cannot edit the rules file"
import json
p = ".quality-rules.json"
d = json.load(open(p))
d["commit"]["types"] = ["feat", "fix", "chore"]
json.dump(d, open(p, "w"), indent=2)
PY
printf 'd\n' >d.txt
git add d.txt
case_refused "Conventional Commits" git commit -q -m "deps: update y"
ok "a project list without deps refuses it"
