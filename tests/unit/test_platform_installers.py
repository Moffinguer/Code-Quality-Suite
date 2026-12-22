"""Tests for the repository side of the installers (PL8 and PL10 of the 7.2.0 platform spec)."""

import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# why: PL8 is still open for these: changing their mode makes the gate reformat or reject them,
# which belongs to a change of their own. None is run by path (the image sets modes itself,
# handlers are sourced). Remove a line when its file is 100755; never add one.
PENDING = frozenset(
    (
        "entrypoint.sh",
        "examples/orchestration/link-agent-files.sh",
        "git-integration/cqs-autoinstall",
        "git-integration/cqs-onclone",
        "handlers/c_cpp.sh",
        "handlers/clojure.sh",
        "handlers/dockerfile.sh",
        "handlers/env.sh",
        "handlers/erlang.sh",
        "handlers/go.sh",
        "handlers/haskell.sh",
        "handlers/java.sh",
        "handlers/jsp.sh",
        "handlers/lua.sh",
        "handlers/markdown.sh",
        "handlers/perl.sh",
        "handlers/php.sh",
        "handlers/properties.sh",
        "handlers/python.sh",
        "handlers/rst.sh",
        "handlers/rust.sh",
        "handlers/shell.sh",
        "handlers/sql.sh",
        "handlers/tex.sh",
        "handlers/toml.sh",
        "handlers/vim.sh",
        "handlers/web.sh",
        "handlers/xml.sh",
        "handlers/yaml.sh",
        "handlers/zig.sh",
        "install/qs-install",
        "log-lib.sh",
        "tests/hooks/cases/testing_guards.sh",
        "tests/noclash/ok/deploy.sh",
        "tests/noclash/ok/posix.sh",
        "tests/noclash/run.py",
    )
)


def git(*args):
    """Run git with ARGS in the repository and return its stdout; raises on a git error."""
    res = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, check=True)
    return res.stdout.decode("utf-8")


@unittest.skipUnless((ROOT / ".git").exists(), "needs a git checkout")
class InstallerFilesTest(unittest.TestCase):
    """The index holds the modes and line endings the installers need on every system."""

    def test_shebang_files_are_executable(self):
        """Every tracked file that starts with #! is 100755 in the index, but the PENDING ones."""
        wrong = []
        for entry in git("ls-files", "-s", "-z").split("\0"):
            if not entry.startswith("100644 "):
                continue
            path = entry.split("\t", 1)[1]
            file = ROOT / path
            if file.is_file() and file.read_bytes()[:2] == b"#!":
                wrong.append(path)
        self.assertEqual(sorted(set(wrong) - PENDING), [])

    def test_line_endings_are_forced(self):
        """Scripts and hooks are eol=lf, the cmd launcher eol=crlf, whatever autocrlf says."""
        for path, eol in (
            ("install.sh", "lf"),
            ("hooks/pre-commit", "lf"),
            ("bootstrap.command", "lf"),
            ("git-integration/cqs-autoinstall", "lf"),
            ("bootstrap.bat", "crlf"),
        ):
            with self.subTest(path=path):
                self.assertTrue(git("check-attr", "eol", "--", path).strip().endswith(": " + eol))


if __name__ == "__main__":
    unittest.main()
