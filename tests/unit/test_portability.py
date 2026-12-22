"""Tests for scripts/portability-check.sh (PL5 of the 7.2.0 platform spec)."""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CHECK = ROOT / "scripts" / "portability-check.sh"
BASH = shutil.which("bash")


def run_check(*args):
    """Run the checker with ARGS and return the CompletedProcess (text output)."""
    return subprocess.run([BASH, str(CHECK), *args], capture_output=True, text=True, check=False)


@unittest.skipUnless(BASH, "bash is required")
class PortabilityCheckTest(unittest.TestCase):
    """The checker flags non-portable shell and accepts annotated or portable lines."""

    def scan(self, body, *flags):
        """Write BODY to a temp .sh file, scan it and return the CompletedProcess."""
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "t.sh").write_text("#!/usr/bin/env bash\n" + body, encoding="utf-8")
            return run_check(*flags, tmp)

    def test_repository_is_clean(self):
        """scripts/, hooks/ and tests/ have no unannotated non-portable line."""
        res = run_check()
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_flags_sed_inplace_without_suffix(self):
        """`sed -i` with no attached suffix is a finding, with file:line."""
        res = self.scan("sed -i 's/a/b/' f\n")
        self.assertEqual(res.returncode, 1)
        self.assertIn("t.sh:2:", res.stdout)

    def test_accepts_sed_inplace_with_suffix(self):
        """`sed -i.bak` works on GNU and BSD."""
        self.assertEqual(self.scan("sed -i.bak 's/a/b/' f\n").returncode, 0)

    def test_flags_gnu_only_flags(self):
        """readlink -f, grep -P, stat -c and date -d are findings."""
        for line in ("readlink -f x", "grep -P 'a' f", "stat -c %s f", "date -d now +%s"):
            with self.subTest(line=line):
                self.assertEqual(self.scan(line + "\n").returncode, 1)

    def test_why_comment_exempts_same_and_next_line(self):
        """A `# why:` on the line or right above accepts the line."""
        self.assertEqual(self.scan("sed -i 's/a/b/' f # why: linux only\n").returncode, 0)
        self.assertEqual(self.scan("# why: linux only\nsed -i 's/a/b/' f\n").returncode, 0)

    def test_comment_lines_are_ignored(self):
        """Prose that mentions a flag is not code."""
        self.assertEqual(self.scan("# use sed -i here\n").returncode, 0)

    def test_bash4_features_need_the_flag(self):
        """Bash 4 features pass by default (bash 5 required) and fail with --bash3."""
        body = "mapfile -t a < f\ndeclare -A m\n"
        self.assertEqual(self.scan(body).returncode, 0)
        res = self.scan(body, "--bash3")
        self.assertEqual(res.returncode, 1)
        self.assertEqual(len(res.stdout.strip().splitlines()), 2)


if __name__ == "__main__":
    unittest.main()
