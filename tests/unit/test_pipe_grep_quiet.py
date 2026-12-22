"""Guard: no "git ... | grep -q" in shell code.

Under "set -o pipefail", grep -q exits at the first match, the producer may die of SIGPIPE and the
pipeline returns 141: a present line is read as absent, at random. Use "grep PATTERN >/dev/null",
which reads all its input. A "# why:" comment on the same or the previous line allows an exception.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# why: git must be in command position, so that a quoted text such as 'git release' is ignored
RACY = re.compile(
    r"(?:^|[(;{!&|]|\b(?:if|elif|while|until|then|do|else)\b)\s*git\s"
    r"(?:(?!&&|\|\||;)[^\n])*?"
    r"(?<!\|)\|(?!\|)\s*grep\s+(?:-[^\sq]+\s+)*(?:-[a-zA-Z]*q|--quiet\b)"
)


def racy_lines(text):
    """Return the 1-based numbers of the lines that start a racy pipeline.

    :param text: the content of a shell script; continued lines are read as one.
    :return: a list of line numbers, without comments and lines excused with "# why:".
    """
    lines = text.split("\n")
    found = []
    i = 0
    while i < len(lines):
        start = i
        joined = lines[i]
        while i + 1 < len(lines) and re.search(r"(\\|\||&&)\s*$", joined):
            i += 1
            joined = joined.rstrip().rstrip("\\") + " " + lines[i].strip()
        i += 1
        if joined.lstrip().startswith("#") or not RACY.search(joined):
            continue
        context = lines[max(start - 1, 0) : i]
        if not any("# why:" in line for line in context):
            found.append(start + 1)
    return found


def shell_files():
    """Return the shell scripts to check: scripts/, hooks/, tests/hooks and the installers."""
    files = [ROOT / "install.sh", ROOT / "bootstrap.sh"]
    files += (ROOT / "scripts").rglob("*.sh")
    files += (p for p in (ROOT / "hooks").iterdir() if p.is_file())
    files += (ROOT / "tests" / "hooks").rglob("*.sh")
    return sorted(files)


class PipeGrepQuietTest(unittest.TestCase):
    """The detector and the repository."""

    def test_detects_racy_pipelines(self):
        """Every short-option cluster with q, extra stages and continued lines are found."""
        for code in (
            "git log | grep -q x",
            'if git log -n1 --format=%B "$s" | grep -qxF y; then',
            'ok "$(git remote | grep -x -q origin)"',
            "! git patch-id --stable | cut -c1 | grep --quiet x",
            "a && git show HEAD:f |\n\tgrep -Eq x",
            "git show-ref \\\n\t| grep -iq x",
        ):
            with self.subTest(code=code):
                self.assertEqual(racy_lines(code), [1])

    def test_ignores_safe_code(self):
        """Safe forms, other producers, comments and excused lines pass."""
        for code in (
            "git log | grep x >/dev/null",
            "printf '%s' \"$x\" | grep -q x",
            "git fetch || grep -q x f",
            "grep -F 'git release' f | grep -q x",
            "# git log | grep -q x",
            "git log | grep -q x # why: one line of output",
            "# why: one line of output\ngit log | grep -q x",
        ):
            with self.subTest(code=code):
                self.assertEqual(racy_lines(code), [])

    def test_repository_has_none(self):
        """No shell script of the suite pipes git into a quiet grep."""
        found = [
            f"{path.relative_to(ROOT).as_posix()}:{number}"
            for path in shell_files()
            for number in racy_lines(path.read_text(encoding="utf-8"))
        ]
        self.assertEqual(found, [], "use 'grep PATTERN >/dev/null' instead of 'grep -q'")


if __name__ == "__main__":
    unittest.main()
