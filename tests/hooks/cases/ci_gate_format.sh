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

# every shape of finding the engine prints -> file, line and col in their own properties
cat >"$T/stub/docker" <<EOF
#!/usr/bin/env bash
case " \$* " in *" QUALITY_MODE=check "*) cat "$T/findings"; exit 0 ;; esac
exec "$T/bin/docker" "\$@"
EOF
mkdir -p "my dir"
: >"my dir/b.py"
printf 'x = 1\n' >c.json

# shape ENGINE_LINE ANNOTATION WHAT: run the gate on one finding and expect exactly that
# annotation; an empty ANNOTATION expects none. Returns: 0, or exits through fail.
shape() {
	printf '%s\n' "$1" >"$T/findings"
	out="$(QS_CI_FORMAT=github ci --push "$topic" "$head" "$tip")" || true
	if [ -z "$2" ]; then
		case "$out" in *"::error"*) fail "$3: $out" ;; *) ok "$3" ;; esac
	else
		printf '%s\n' "$out" | grep -qxF -- "$2" && ok "$3" || fail "$3: $out"
	fi
}
shape '[qs:python:ruff] a.py:3:8: E501 long' '::error file=a.py,line=3,col=8::ruff E501 long' "line and column"
shape $'[qs:java:pmd] a.py:3:\tRule:\tmessage' $'::error file=a.py,line=3::pmd Rule:\tmessage' "tab after the line"
shape '[qs:python:ruff] my dir/b.py:3:8: E501 long' '::error file=my dir/b.py,line=3,col=8::ruff E501 long' "path with spaces"
shape '[qs:python:ruff] /workspace/my dir/b.py:3: E501 long' '::error file=my dir/b.py,line=3::ruff E501 long' "container path"
shape '[qs:python:ruff] C:\repo\a,b.py:3:8: E501 long' '::error file=C%3A/repo/a%2Cb.py,line=3,col=8::ruff E501 long' "Windows path"
shape '[qs:_global:qs-encoding] my dir/b.py: 100% broken' '::error file=my dir/b.py::qs-encoding 100%25 broken' "no line"
shape '[qs:json:qs-json] c.json: line 3 col 5: bad value' '::error file=c.json,line=3,col=5::qs-json line 3 col 5: bad value' "line in the message"
shape '[qs:python:qs-merge] c.json: merge-conflict marker at line 7' '::error file=c.json,line=7::qs-merge merge-conflict marker at line 7' "at line in the message"
shape '[qs:python:ruff] Found 1 error: see above' '' "text that names no file"
