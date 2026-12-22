"""Gate scope: only the changed hunks are formatted and judged (QS_GATE_SCOPE).

python3 -m unittest discover -s tests/unit -v
"""

import os
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import runner  # noqa: E402
import scope  # noqa: E402

OLD = "a  =1\nb  =2\nc  =3\n"
SHFMT_DIFF = [
    "diff x.sh.orig x.sh",
    "--- x.sh.orig",
    "+++ x.sh",
    "@@ -1,1 +1,1 @@",
    "-a  =1",
    "+a=1",
    "@@ -3,1 +3,1 @@",
    "-c  =3",
    "+c=3",
]


class ScopeTest(unittest.TestCase):
    def test_comment_only_change_has_one_range(self):
        self.assertEqual(scope.changed_ranges(["a\n", "b\n"], ["a\n", "# c\n", "b\n"]), [(2, 2)])

    def test_mode_only_change_has_no_range(self):
        self.assertEqual(scope.changed_ranges(["a\n"], ["a\n"]), [])

    def test_merge_keeps_only_changes_on_changed_lines(self):
        new = "a=1\nb=2\nc=3\n"
        self.assertEqual(scope.merge(OLD, new, [(2, 2)]), "a  =1\nb=2\nc  =3\n")
        self.assertEqual(scope.merge(OLD, new, []), OLD)
        self.assertEqual(scope.merge(OLD, new, None), new)

    def test_filter_drops_hunks_outside_the_ranges(self):
        kept, seen = scope.filter_output(SHFMT_DIFF, {"x.sh": [(3, 3)]})
        self.assertEqual(seen, {"x.sh": 1})
        self.assertIn("+c=3", kept)
        self.assertNotIn("+a=1", kept)
        kept, seen = scope.filter_output(SHFMT_DIFF, {"x.sh": [(2, 2)]})
        self.assertEqual((kept, seen), ([], {"x.sh": 0}))

    def test_filter_located_findings(self):
        out = ["x.sh:2:1: warning: a", "x.sh:9:1: error: b"]
        self.assertEqual(scope.filter_output(out, {"x.sh": [(9, 9)]})[0], [out[1]])

    def test_scope_off_without_base_or_when_full(self):
        self.assertFalse(scope.enabled({}))
        self.assertFalse(scope.enabled({"QS_BASE_REV": "HEAD", "QS_GATE_SCOPE": "full"}))
        self.assertTrue(scope.enabled({"QS_BASE_REV": "HEAD"}))


class ScopedRunTest(unittest.TestCase):
    def _run(self, mode, ranges, output, text=OLD):
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "x.sh"), "w", newline="") as fh:
                fh.write(text)
            ctx = runner.Ctx(d, mode, d, {}, set())
            ctx.scope = {"x.sh": ranges}
            tool = {"id": "shfmt", "role": "format"}

            def call():
                res = runner.StepResult("shfmt", "format")
                if mode == "fix":
                    with open(os.path.join(d, "x.sh"), "w", newline="") as fh:
                        fh.write("a=1\nb=2\nc=3\n")
                else:
                    res.status["x.sh"], res.output = "ERROR", output
                return res

            res = runner._scoped(tool, ctx, ["x.sh"], call)
            with open(os.path.join(d, "x.sh"), newline="") as fh:
                return res, fh.read()

    def test_check_passes_when_findings_are_on_old_lines(self):
        res, _ = self._run("check", [(2, 2)], SHFMT_DIFF)
        self.assertEqual(res.status["x.sh"], "SUCCESS")

    def test_check_still_reports_a_changed_line(self):
        res, _ = self._run("check", [(3, 3)], SHFMT_DIFF)
        self.assertEqual(res.status["x.sh"], "ERROR")

    def test_fix_formats_only_changed_lines(self):
        _, text = self._run("fix", [(2, 2)], [])
        self.assertEqual(text, "a  =1\nb=2\nc  =3\n")

    def test_fix_leaves_a_mode_only_change_alone(self):
        _, text = self._run("fix", [], [])
        self.assertEqual(text, OLD)

    def test_full_scope_judges_the_whole_file(self):
        with mock.patch.dict(os.environ, {"QS_GATE_SCOPE": "full", "QS_BASE_REV": "HEAD"}):
            self.assertEqual(scope.build("/nonexistent", ["x.sh"], {"x.sh": b"a\n"}), {})

    def test_a_name_inside_another_name_is_not_blamed(self):
        for prefix in ("tests/", "./tests/", "/work/tests/"):
            res = runner.StepResult("shellcheck", "lint")
            out = f"{prefix}publish_ot.sh:21:24: warning: untouched line [SC2178]"
            runner._attribute(res, ["lib/ot.sh", "tests/publish_ot.sh"], False, out)
            self.assertEqual(res.status, {"lib/ot.sh": "SUCCESS", "tests/publish_ot.sh": "ERROR"})


NEW = "a  =1\nb=2\nc  =3\n"  # only line 2 changed against OLD
FINDINGS = ["x.sh:1:1: error: untouched", "x.sh:2:1: error: changed", "x.sh:3:1: error: untouched"]


class FullScopeTest(unittest.TestCase):
    def _kept(self, env, lines):
        """Findings the gate shows for NEW under the environment env (scope from build)."""
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "x.sh"), "w", newline="") as fh:
                fh.write(NEW)
            with mock.patch.dict(os.environ, env, clear=True):
                ranges = scope.build(d, ["x.sh"], {"x.sh": OLD.encode()})
            return scope.filter_output(lines, ranges)[0]

    def test_default_drops_findings_on_untouched_lines(self):
        self.assertEqual(self._kept({"QS_BASE_REV": "HEAD"}, FINDINGS), [FINDINGS[1]])

    def test_full_judges_untouched_lines_too(self):
        env = {"QS_BASE_REV": "HEAD", "QS_GATE_SCOPE": "full"}
        self.assertEqual(self._kept(env, FINDINGS), FINDINGS)

    def test_full_builds_no_scope_so_every_file_is_whole(self):
        env = {"QS_BASE_REV": "HEAD", "QS_GATE_SCOPE": "full"}
        with tempfile.TemporaryDirectory() as d, mock.patch.dict(os.environ, env, clear=True):
            self.assertEqual(scope.build(d, ["x.sh"], {"x.sh": OLD.encode()}), {})


if __name__ == "__main__":
    unittest.main()
