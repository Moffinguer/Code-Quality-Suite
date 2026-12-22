#!/usr/bin/env bash
# Cases of the pre-commit restore (7.2.0 precommit_unstaged): a FAILED partial commit must leave
# the unstaged edits of other files in the work tree, and a successful one must keep them too.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -euo pipefail
# shellcheck source=tests/hooks/case-lib.sh
. "$SUITE/tests/hooks/case-lib.sh"
case_sandbox
# why: Git for Windows turns core.autocrlf on for the whole system, and a restored file gets CRLF
git config core.autocrlf false

printf 'x = 1\n' >keep.py
printf 'one\n' >notes.txt
git add keep.py notes.txt
git commit -q -m "feat: base files" || fail "base commit"

# failure: staged file broken (gate failure) + unstaged edit in another file
printf 'def broken(:\n  pass\n' >bad.py
git add bad.py
printf 'one\nUNSTAGED_EDIT\n' >notes.txt
if git commit -q -m "feat: broken" 2>/dev/null; then fail "broken code was committed"; fi
grep -q UNSTAGED_EDIT notes.txt && ok "failed commit: unstaged edit still in the work tree" || fail "unstaged edit lost on gate failure"
[ ! -e .git/quality-suite/unstaged.backup.patch ] && ok "failed commit: backup patch cleaned" || fail "backup patch left behind"
git reset -q HEAD bad.py
rm -f bad.py
git checkout -q -- notes.txt

# failure with a SIGTERM-free early abort: staged and unstaged edits in the same file
printf 'def broken(:\n  pass\n' >keep.py
git add keep.py
printf 'def broken(:\n  pass\nUNSTAGED_SAME = 1\n' >keep.py
if git commit -q -m "feat: broken same" 2>/dev/null; then fail "broken code was committed (same file)"; fi
grep -q UNSTAGED_SAME keep.py && ok "failed commit: unstaged edit of the same file kept" || fail "same-file unstaged edit lost"
git reset -q HEAD keep.py
git checkout -q -- keep.py

# success path: unstaged edit in another file survives and is not committed
printf 'y = 2\n' >good.py
git add good.py
printf 'one\nUNSTAGED_OK\n' >notes.txt
git commit -q -m "feat: good" || fail "good commit refused"
grep -q UNSTAGED_OK notes.txt && ok "success: unstaged edit kept" || fail "unstaged edit lost on success"
git show HEAD:notes.txt | grep UNSTAGED_OK >/dev/null && fail "unstaged edit committed" || ok "success: unstaged edit not committed"

# formatter rewrites the staged file that ALSO has an unstaged hunk (fake docker edits it like a formatter)
REAL_DOCKER="$(command -v docker)"
mkdir -p "$T/fmtbin"
cat >"$T/fmtbin/docker" <<FAKE
#!/usr/bin/env bash
# why: simulate a formatter: when the hook runs the engine, rewrite the marker in the work tree
if [ "\${1:-}" = run ] && [[ " \$* " == *QS_EXEC_FILES* ]]; then sed -i 's/FMT_ME/formatted/' "\$FMT_FILE" 2>/dev/null || true; fi
exec "$REAL_DOCKER" "\$@"
FAKE
chmod +x "$T/fmtbin/docker"
export FMT_FILE=fmt.txt
body="$(seq 1 30)"
printf '%s\n' "$body" >fmt.txt
git add fmt.txt
git commit -q -m "chore: add fmt file" || fail "fmt base commit"
for where in far near; do
	# staged: line 1 changed; unstaged: a line far from it (far) or right next to it (near)
	{
		echo "FMT_ME"
		seq 2 30
	} >fmt.txt
	git add fmt.txt
	if [ "$where" = far ]; then {
		echo "FMT_ME"
		seq 2 29
		echo "UNSTAGED_$where"
	} >fmt.txt; else {
		echo "FMT_ME"
		echo "UNSTAGED_$where"
		seq 2 30
	} >fmt.txt; fi
	before="$(cat fmt.txt)"
	rc=0
	PATH="$T/fmtbin:$PATH" git commit -q -m "chore: fmt $where" 2>&1 || rc=$?
	grep -q "UNSTAGED_$where" fmt.txt && ok "formatter + unstaged hunk ($where): unstaged edit kept" || fail "unstaged edit lost ($where)"
	if [ "$rc" -ne 0 ]; then
		[ "$(cat fmt.txt)" = "$before" ] && ok "refused ($where): work tree untouched" || {
			diff <(echo "$before") fmt.txt >&2
			fail "work tree changed on refusal ($where)"
		}
		git reset -q --hard HEAD
	else
		git show HEAD:fmt.txt | grep "UNSTAGED_$where" >/dev/null && fail "unstaged edit committed ($where)" || ok "committed ($where): unstaged edit not committed"
		git checkout -q -- fmt.txt
	fi
done

# shebang marking: a big staged blob must not break a pipe; only a "#!" on line 1 counts
git reset -q --hard HEAD
seq 1 50000 >big.txt
printf '#!/usr/bin/env bash\necho hi\n' >"tool name.sh"
printf 'text\n#!/not/a/shebang\n' >late.txt
git add big.txt "tool name.sh" late.txt
out="$(git commit -m "feat: shebang marks" 2>&1)" || fail "shebang commit refused: $out"
grep -q 'unable to stream' <<<"$out" && fail "broken pipe on a big blob: $out" || ok "big blob: no broken pipe"
git ls-files -s -- "tool name.sh" | grep '^100755 ' >/dev/null && ok "shebang script marked 100755" || fail "not marked: $out"
git ls-files -s -- late.txt big.txt | grep '^100755 ' >/dev/null && fail "file without a shebang marked" || ok "no shebang: not marked"
