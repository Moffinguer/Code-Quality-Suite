#!/usr/bin/env bash
# Cases of ci-check.sh with QS_CI_FORMAT=github (GJ5): one finding -> exact ::error annotation,
# the step summary table, and the default output unchanged. A stub docker prints the finding for
# the check run; every other docker call goes to the fake docker.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox squash

export QUALITY_SUITE_DIR="$SUITE"
unset QS_CI_FORMAT GITHUB_STEP_SUMMARY
mkdir -p "$T/stub"
cat >"$T/stub/docker" <<EOF
#!/usr/bin/env bash
case " \$* " in *" QUALITY_MODE=check "*) printf '[qs:python:ruff-format] a.py:3: E501 too long\n'; exit 0 ;; esac
exec "$T/bin/docker" "\$@"
EOF
chmod +x "$T/stub/docker"
export PATH="$T/stub:$PATH"

# ci ARGS...: run ci-check.sh and print its output. Returns: its status.
ci() { "$SUITE/scripts/ci-check.sh" "$@" 2>&1; }

head="$(git rev-parse HEAD)"
printf 'x = 1\n' >a.py
git add a.py
git commit -q --no-verify -m "feat: a"
tip="$(git rev-parse HEAD)"
topic=refs/heads/9.9.9/1/topic

# default format: the finding line passes through, no annotation, no summary written
out="$(ci --push "$topic" "$head" "$tip")" || true
case "$out" in *"[qs:python:ruff-format] a.py:3: E501 too long"*) ok "default output unchanged" ;; *) fail "default output: $out" ;; esac
case "$out" in *"::error"*) fail "annotation in default format" ;; *) ok "no annotation by default" ;; esac

# github format: one finding -> exact annotation and a summary table
sum="$T/summary.md"
: >"$sum"
out="$(QS_CI_FORMAT=github GITHUB_STEP_SUMMARY="$sum" ci --push "$topic" "$head" "$tip")" || true
printf '%s\n' "$out" | grep -qxF '::error file=a.py,line=3::ruff-format E501 too long' &&
	ok "exact annotation" || fail "annotation: $out"
grep -qxF '| Tool | File | Line | Message |' "$sum" && grep -qxF '| ruff-format | a.py | 3 | E501 too long |' "$sum" &&
	ok "summary table" || fail "summary: $(cat "$sum")"
