"""The Spanish manual of the git commands and its English copy describe the same commands.

docs/GIT-COMMANDS.md is what `git ayuda` prints; docs/en/GIT-COMMANDS.md feeds the generated
git-commands skill. Run: python -m unittest discover -s tests/unit
"""

import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPANISH = os.path.join("docs", "GIT-COMMANDS.md")
ENGLISH = os.path.join("docs", "en", "GIT-COMMANDS.md")
FENCE = re.compile(r"^\s*```")
CODE_SPAN = re.compile(r"`([^`]+)`")
COMMAND = re.compile(r"^git ([a-z][a-z-]*)")


def read(rel):
    """Text of a repository file.

    Args:
        rel: path relative to the repository root.

    Returns:
        str: the file content.

    Raises:
        OSError: when the file cannot be read.
    """
    with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
        return fh.read()


def split_fences(text):
    """Separate the prose of a Markdown text from its fenced code blocks.

    Args:
        text: the Markdown source.

    Returns:
        tuple[str, int]: the text outside the fences and the number of fenced blocks.
    """
    prose, inside, blocks = [], False, 0
    for line in text.split("\n"):
        if FENCE.match(line):
            blocks += 0 if inside else 1
            inside = not inside
        elif not inside:
            prose.append(line)
    return "\n".join(prose), blocks


def command_headings(text):
    """Headings of the command sections, in order.

    Args:
        text: the Markdown source.

    Returns:
        list[str]: the lines that start with '### git '.
    """
    return [ln for ln in split_fences(text)[0].split("\n") if ln.startswith("### git ")]


def inline_commands(text):
    """Git commands named in inline code.

    Args:
        text: the Markdown source.

    Returns:
        set[str]: the word after 'git' of each inline code span that starts with 'git '.
    """
    spans = CODE_SPAN.findall(split_fences(text)[0])
    found = (COMMAND.match(" ".join(span.split())) for span in spans)
    return {m.group(1) for m in found if m}


class GitCommandsParity(unittest.TestCase):
    """Both languages of the manual stay in step."""

    def setUp(self):
        """Read both manuals."""
        self.spanish, self.english = read(SPANISH), read(ENGLISH)

    def test_same_command_headings(self):
        """Both manuals have the same command sections in the same order."""
        self.assertTrue(command_headings(self.english))
        self.assertEqual(command_headings(self.spanish), command_headings(self.english))

    def test_same_number_of_code_blocks(self):
        """Both manuals have the same number of fenced code blocks."""
        self.assertEqual(split_fences(self.spanish)[1], split_fences(self.english)[1])

    def test_same_inline_commands(self):
        """Both manuals name the same git commands in inline code."""
        self.assertEqual(inline_commands(self.spanish), inline_commands(self.english))


if __name__ == "__main__":
    unittest.main()
