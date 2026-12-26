"""Unit tests for tools that run their files in groups under one shared process limit."""

import os
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import runner  # noqa: E402

# why: a stand-in linter: it prints one finding per file that contains BAD, waits longer for
# small files so that groups finish out of order, and dies without output on a CRASH file
LINTER = """
import os, sys, time
rc = 0
for f in sys.argv[1:]:
    text = open(f, encoding="utf-8").read()
    if "CRASH" in text:
        sys.exit(3)
    time.sleep(0.05 if os.path.getsize(f) < 50 else 0)
    if "BAD" in text:
        print(f"{f}:1:1: warning: bad")
        print("  continuation of " + f[0])
        rc = 1
sys.exit(rc)
"""


class SplitTools(unittest.TestCase):
    """A split tool must report exactly what one process over all files reports."""

    def setUp(self):
        """Create a folder for the files and the stand-in linter."""
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = self.tmp.name

    def files(self, contents):
        """Write one file per text.

        Args:
            contents: the texts.

        Returns:
            list: the names, f0, f1, ...
        """
        names = [f"f{i}.sh" for i in range(len(contents))]
        for name, text in zip(names, contents, strict=True):
            with open(os.path.join(self.root, name), "w", encoding="utf-8") as fh:
                fh.write(text)
        return names

    def lint(self, files, jobs, **keys):
        """Run the stand-in linter.

        Args:
            files: the files.
            jobs: the process limit.
            **keys: registry keys of the tool.

        Returns:
            runner.StepResult: the result.
        """
        tool = {
            "id": "fake",
            "role": "lint",
            "cmd": {"check": [sys.executable, "-c", LINTER, "{files}"]},
            **keys,
        }
        ctx = runner.Ctx(self.root, "check", self.root, {}, set())
        ctx.charsets = {}
        with (
            mock.patch.dict(os.environ, {"QS_JOBS": str(jobs)}),
            mock.patch.object(runner, "_SLOTS", threading.BoundedSemaphore(jobs)),
        ):
            return runner.run_tool(tool, {}, None, ctx, files, None)

    def test_same_output_and_statuses_as_one_process(self):
        """Findings come in file order, whatever group finishes first."""
        files = self.files(["BAD", "ok", "BAD " + "x" * 200, "ok " + "x" * 90, "BAD"])
        whole, parts = self.lint(files, 1, split=True), self.lint(files, 4, split=True)
        self.assertEqual(parts.output, whole.output)
        self.assertEqual(parts.status, whole.status)
        self.assertEqual(
            [f for f, s in parts.status.items() if s == "ERROR"], ["f0.sh", "f2.sh", "f4.sh"]
        )

    def test_crash_of_a_group_is_not_hidden_by_findings_of_another(self):
        """The files of a group that dies silently are errors."""
        files = self.files(["BAD " + "x" * 200, "CRASH"])
        res = self.lint(files, 2, split=True)
        self.assertEqual(res.status, {"f0.sh": "ERROR", "f1.sh": "ERROR"})

    def test_split_if_rule_needs_the_rule(self):
        """Without the rule the tool keeps all files in one process."""
        files = self.files(["ok"] * 4)
        with mock.patch.object(runner, "_split_by_size") as split:
            self.lint(files, 4, split=True, split_if_rule="--external-sources")
        split.assert_not_called()

    def test_groups_are_balanced_by_size_and_keep_every_file(self):
        """The biggest file gets its own group and the order inside a group is kept."""
        files = self.files(["x" * 10, "x" * 1000, "x" * 10, "x" * 10])
        groups = runner._split_by_size(self.root, files, 2)
        self.assertEqual(groups, [["f1.sh"], ["f0.sh", "f2.sh", "f3.sh"]])

    def test_limit_from_environment_and_cpu_count(self):
        """QS_JOBS wins; without it the CPU count is capped at 16."""
        for value, cpus, want in (("3", 64, 3), ("", 64, 16), ("0", 4, 4), ("x", None, 1)):
            with (
                mock.patch.dict(os.environ, {"QS_JOBS": value}),
                mock.patch.object(runner.os, "cpu_count", return_value=cpus),
                mock.patch.object(runner, "CGROUP_CPU_MAX", os.path.join(self.root, "none")),
            ):
                self.assertEqual(runner.max_jobs(), want)

    def test_cpu_quota_of_the_container(self):
        """A CPU quota lowers the count; no quota keeps it."""
        path = os.path.join(self.root, "cpu.max")
        for text, want in (("400000 100000", 4), ("50000 100000", 1), ("max 100000", 8)):
            with open(path, "w", encoding="ascii") as fh:
                fh.write(text + "\n")
            with (
                mock.patch.object(runner.os, "cpu_count", return_value=8),
                mock.patch.object(runner, "CGROUP_CPU_MAX", path),
            ):
                self.assertEqual(runner.cpu_count(), want)

    def test_limit_is_shared_by_all_callers(self):
        """Processes started from different threads never exceed the limit."""
        running, peak, lock = [0], [0], threading.Lock()

        def fake(*_args, **_kw):
            """Stand in for subprocess.run and record how many run at once."""
            with lock:
                running[0] += 1
                peak[0] = max(peak[0], running[0])
            time.sleep(0.02)
            with lock:
                running[0] -= 1
            return mock.Mock(returncode=0, stdout="", stderr="")

        with (
            mock.patch.object(runner, "_SLOTS", threading.BoundedSemaphore(2)),
            mock.patch.object(runner.subprocess, "run", fake),
        ):
            threads = [
                threading.Thread(target=runner._run, args=(["x"], None, None, 5)) for _ in range(6)
            ]
            for t in threads:
                t.start()
            for t in threads:
                t.join()
        self.assertEqual(peak[0], 2)


if __name__ == "__main__":
    unittest.main()
