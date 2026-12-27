"""Unit tests: the readable-commands skill ships with the AI template.

python3 -m unittest discover -s tests/unit -v
"""

import os
import re
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKILL_PATH = os.path.join(".agents", "skills", "readable-commands", "SKILL.md")
MAX_LINES = 80


def read(path):
    """Return the text of a file.

    Args:
        path: absolute path of a UTF-8 file.

    Returns:
        The file content.

    Raises:
        OSError: when the file cannot be read.
    """
    with open(path, encoding="utf-8") as handle:
        return handle.read()


class ReadableCommandsTest(unittest.TestCase):
    """The skill is well formed, listed and installed."""

    def test_front_matter_and_size(self):
        """The skill has its name, an always-on description and at most 80 lines."""
        text = read(os.path.join(ROOT, "ai-template", SKILL_PATH))
        match = re.match(r'---\nname: (\S+)\ndescription: "(.+)"\n---\n', text)
        self.assertIsNotNone(match)
        self.assertEqual(match.group(1), "readable-commands")
        self.assertIn("Use always", match.group(2))
        self.assertLessEqual(len(text.splitlines()), MAX_LINES)

    def test_listed(self):
        """The AGENTS.md template and the skills manual name the skill."""
        for parts in (("ai-template", "AGENTS.md"), ("docs", "SKILLS.md")):
            self.assertIn("`readable-commands`", read(os.path.join(ROOT, *parts)))

    def test_template_installs_it(self):
        """ai-init.sh copies the skill to the folders of every agent."""
        with tempfile.TemporaryDirectory() as repo:
            subprocess.run(["git", "init", "--quiet", repo], check=True)
            subprocess.run(
                ["bash", os.path.join(ROOT, "scripts", "ai-init.sh").replace(os.sep, "/"), "."],
                cwd=repo,
                env={**os.environ, "QS_SHARED": "0"},
                check=True,
                capture_output=True,
            )
            installed = read(os.path.join(repo, SKILL_PATH))
            synced = read(os.path.join(repo, ".claude", "skills", "readable-commands", "SKILL.md"))
        self.assertEqual(installed, synced)
        self.assertIn("name: readable-commands", installed)


if __name__ == "__main__":
    unittest.main()
