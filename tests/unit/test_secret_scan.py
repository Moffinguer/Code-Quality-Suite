"""Unit tests for the single Gitleaks scan of a run (engine/secret_scan.py).

The secrets are built at run time, so none is committed. A stub replaces Gitleaks to provoke
failures; the tests of the real tool are skipped where it is not installed.
"""

import contextlib
import io
import os
import shutil
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import runner  # noqa: E402
import secret_scan  # noqa: E402

import registry  # noqa: E402

REG = registry.Registry(  # type: ignore[attr-defined, unused-ignore]
    os.path.join(ROOT, "registry", "registry.json")
)
# why: joined at run time, so the repository holds no literal secret
LINE = "tok" + 'en = "gh' + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xY2zA4" + '"'
RULE = "github-pat"
NAMES = ["plain.py", "with space/é ñ.py", "-dash.py"]
STUB = """#!/usr/bin/env python3
import os, sys, time
mode = os.environ["STUB"]
report = sys.argv[sys.argv.index("--report-path") + 1]
open(os.environ["STUB_SEEN"], "w").write(os.getcwd())
if mode == "slow":
    time.sleep(30)
if mode == "garbage":
    open(report, "w").write("not json")
if mode == "clean" or mode == "failed":
    open(report, "w").write("[]")
sys.exit(0 if mode in ("clean", "silent", "garbage") else 2)
"""


class Sandbox(unittest.TestCase):
    """A temporary repository that is the working directory of each test."""

    def setUp(self):
        """Create the folder and enter it."""
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.root = os.path.realpath(holder.name)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.root)

    def write(self, rel, text):
        """Write a file of the repository.

        Args:
            rel: the repository-relative path.
            text: its content.
        """
        os.makedirs(os.path.dirname(os.path.join(self.root, rel)), exist_ok=True)
        with open(os.path.join(self.root, rel), "w", encoding="utf-8") as fh:
            fh.write(text + "\n")

    def scan(self, files, options=()):
        """Run the scan.

        Args:
            files: the repository-relative paths.
            options: the Gitleaks options.

        Returns:
            tuple: (exit code, output).
        """
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = secret_scan.main(["--redact", "--exit-code", "1", *options, "--", *files])
        return code, out.getvalue()


class TestOptions(unittest.TestCase):
    def test_relative_paths_start_at_the_root(self):
        """Path options work although Gitleaks runs in another folder."""
        out, names = secret_scan.absolute_options(
            ["--redact", "-c", "a.toml", "--baseline-path=b.json", "--exit-code", "1"], "/repo"
        )
        self.assertEqual(out[2], os.path.join("/repo", "a.toml"))
        self.assertEqual(out[3], "--baseline-path=" + os.path.join("/repo", "b.json"))
        self.assertEqual(out[4:], ["--exit-code", "1"])
        self.assertIn("-c", names)

    def test_one_process_for_all_files(self):
        """The registry hands every file to a single run."""
        tool = REG.tools["gitleaks"]
        self.assertTrue(tool.get("batch", True))
        self.assertEqual(tool["cmd"]["check"][-2:], ["--", "{files}"])


@unittest.skipIf(os.name == "nt", "the stub needs a shebang")
class TestFailures(Sandbox):
    def setUp(self):
        """Put the stub first on PATH."""
        super().setUp()
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        stub = os.path.join(holder.name, "gitleaks")
        with open(stub, "w", encoding="utf-8") as fh:
            fh.write(STUB)
        os.chmod(stub, 0o755)
        self.seen = os.path.join(holder.name, "seen")
        path = holder.name + os.pathsep + os.environ["PATH"]
        env = mock.patch.dict(os.environ, {"PATH": path, "STUB_SEEN": self.seen})
        env.start()
        self.addCleanup(env.stop)
        for name in NAMES:
            self.write(name, "x = 1")

    def assert_every_file_fails(self, mode):
        """Check that a broken scan names every file and removes the tree.

        Args:
            mode: the behaviour of the stub.
        """
        os.environ["STUB"] = mode
        code, out = self.scan(NAMES)
        self.assertEqual(code, 1, out)
        for name in NAMES:
            self.assertIn(f"{name}: not scanned for secrets", out)
        with open(self.seen, encoding="utf-8") as fh:
            self.assertFalse(os.path.exists(fh.read()))

    def test_crash(self):
        """A crash without report."""
        self.assert_every_file_fails("crash")

    def test_failure_with_empty_report(self):
        """A failing exit code without findings."""
        self.assert_every_file_fails("failed")

    def test_missing_and_unreadable_report(self):
        """A success exit code does not pass without a readable report."""
        self.assert_every_file_fails("silent")
        self.assert_every_file_fails("garbage")

    def test_timeout(self):
        """A scan that does not end."""
        with mock.patch.object(secret_scan, "TIMEOUT", 1):
            self.assert_every_file_fails("slow")

    def test_file_that_cannot_be_copied(self):
        """Only the file concerned fails."""
        os.environ["STUB"] = "clean"
        code, out = self.scan(["plain.py", "gone.py", "../outside.py"])
        self.assertEqual(code, 1, out)
        self.assertIn("gone.py: not scanned", out)
        self.assertIn("../outside.py: not scanned", out)
        self.assertNotIn("plain.py", out)

    def test_engine_marks_every_file(self):
        """Through the engine, a crash is an error of every file."""
        os.environ["STUB"] = "crash"
        ctx = runner.Ctx(self.root, "check", self.root, {}, set())
        with mock.patch.object(runner, "SUITE", ROOT):
            res = runner.run_tool(REG.tools["gitleaks"], {}, None, ctx, NAMES, None, "_global")
        self.assertEqual(res.status, dict.fromkeys(NAMES, "ERROR"))


@unittest.skipUnless(shutil.which("gitleaks"), "gitleaks is not installed")
class TestGitleaks(Sandbox):
    def test_findings_name_repository_paths(self):
        """Odd names are scanned, reported by path and redacted."""
        for name in NAMES:
            self.write(name, LINE)
        self.write("clean.py", "x = 1")
        code, out = self.scan([*NAMES, "clean.py"])
        self.assertEqual(code, 1, out)
        for name in NAMES:
            self.assertIn(f"{name}:1: secret found by rule {RULE}", out)
        self.assertNotIn("clean.py", out)
        self.assertNotIn(LINE.split('"')[1], out)

    def test_clean_files_pass(self):
        """No secret, no finding."""
        self.write("clean.py", "x = 1")
        self.assertEqual(self.scan(["clean.py"])[0], 0)

    def test_files_outside_the_run_are_not_scanned(self):
        """Only the files of the run count."""
        self.write("clean.py", "x = 1")
        self.write("other.py", LINE)
        self.assertEqual(self.scan(["clean.py"])[0], 0)

    def test_ignore_file_and_allow_comment(self):
        """Fingerprints relative to the root and inline comments still silence."""
        self.write("sub/a.py", LINE)
        self.write("b.py", LINE + "  # gitleaks:allow")
        self.write(".gitleaksignore", f"sub/a.py:{RULE}:1")
        code, out = self.scan(["sub/a.py", "b.py"])
        self.assertEqual(code, 0, out)

    def test_project_config(self):
        """A config passed by argument applies; one among the files changes nothing."""
        self.write("sub/a.py", LINE)
        allow = '[extend]\nuseDefault = true\n[[allowlists]]\npaths = ["sub/.*"]'
        self.write(".gitleaks.toml", allow)
        code, out = self.scan(["sub/a.py", ".gitleaks.toml"])
        self.assertEqual(code, 1, out)
        code, out = self.scan(["sub/a.py"], ["--config", ".gitleaks.toml"])
        self.assertEqual(code, 0, out)

    @unittest.skipIf(os.name == "nt", "symbolic links need privileges")
    def test_symbolic_links(self):
        """A link is left out, as Gitleaks does, unless asked to follow it."""
        self.write("real.py", LINE)
        os.symlink("real.py", "link.py")
        os.symlink("nowhere", "broken.py")
        self.assertEqual(self.scan(["link.py", "broken.py"])[0], 0)
        code, out = self.scan(["link.py"], ["--follow-symlinks"])
        self.assertEqual(code, 1, out)
        self.assertIn("link.py:1:", out)


if __name__ == "__main__":
    unittest.main()
