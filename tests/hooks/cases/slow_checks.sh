#!/usr/bin/env bash
# Slow checks: off by default, and a failing one stops git publicar before anything is pushed.
# The checks themselves are covered by tests/unit/test_slow_checks.py; here the docker of the case
# answers each run of engine/slow_checks.py with the status in SLOW_RC.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"

case_sandbox squash
stub="$(mktemp -d "$T/slow-XXXX")"
cat >"$stub/docker" <<STUB
#!/usr/bin/env bash
case "\$*" in *"slow_checks.py run "*)
	echo "\${!#}" >>"$stub/ran"
	exit "\${SLOW_RC:-0}"
	;;
esac
exec "$(command -v docker)" "\$@"
STUB
chmod +x "$stub/docker"
export PATH="$stub:$PATH"

out="$(bash "$SUITE/scripts/slow-checks.sh" 2>&1)" || fail "off: $out"
grep -q 'no slow check is enabled' <<<"$out" && [ ! -f "$stub/ran" ] && ok "off by default: nothing runs" ||
	fail "off: $out"

v=9.3.0
git np "$v" >/dev/null && git push -q origin "$v/ORIGINAL" 2>/dev/null || fail "tree $v"
git np a >/dev/null && git push -q origin "$v/a/ORIGINAL" 2>/dev/null || fail "OT a"
git nr work >/dev/null || fail "nr work"
case_commit a.txt 'from a' "feat: work of a"
git integra --yes -m "feat(a): add module a" >/dev/null 2>&1 || fail "integra"
git push -q origin "$v/a/ORIGINAL" 2>/dev/null || fail "push OT"
git release --yes >/dev/null 2>&1 || fail "OT release"
git release --version "$v" --yes >/dev/null 2>&1 || fail "version release"
git checkout -q develop

python3 - <<'PY' || fail "enable the checks"
import json
p = ".quality-rules.json"
d = json.load(open(p))
d["slow_checks"] = {"run": ["coverage", "dependencies"]}
json.dump(d, open(p, "w"), indent=2)
PY

before="$(git ls-remote origin)"
dev="$(git rev-parse develop)"
out="$(SLOW_RC=1 git publicar --version "$v" --yes 2>&1)" && fail "publicar passed a failing check: $out"
grep -q 'the slow checks failed' <<<"$out" && [ "$(git ls-remote origin)" = "$before" ] &&
	[ "$(git rev-parse develop)" = "$dev" ] && [ "$(cat "$stub/ran")" = $'coverage\ndependencies' ] &&
	ok "a failing check stops git publicar before any push; every check still ran" || fail "block: $out"
grep -q 'tool:diff-cover tool:osv-scanner' "$FAKE_DOCKER_DIR/calls.log" &&
	ok "the tools of the enabled checks are installed on demand" || fail "install: $(cat "$FAKE_DOCKER_DIR/calls.log")"

rm -f "$stub/ran"
out="$(git publicar --version "$v" --yes 2>&1)" || fail "publicar with passing checks: $out"
[ -s "$stub/ran" ] && [ "$(git ls-remote --heads origin refs/heads/develop | cut -f1)" = "$(git rev-parse develop)" ] &&
	[ "$(git rev-parse develop)" != "$dev" ] && ok "with passing checks it publishes" || fail "publish: $out"
