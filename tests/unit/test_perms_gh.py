"""Unit tests for the PG1 agent permissions on GitHub commands (8.0.0).

Checks the tracked agent settings template (`ai-template/.claude/settings.json`): it parses as
JSON, every PG1 deny and allow command is present in the `Bash(<command>:*)` prefix form, and no
entry is duplicated. The repository's own `.claude/settings.json` is git-ignored and personal, so
it is not checked here.

python3 -m unittest tests.unit.test_perms_gh -v
"""

import json
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TEMPLATE = os.path.join(ROOT, "ai-template", ".claude", "settings.json")

# PG1 deny commands (docs/8.0.0/spec.md). Each denies the command with any arguments.
PG1_DENY = [
    "git configurar-github",
    "bash */gh-settings.sh",
    "gh api -X",
    "gh api --method",
    "gh ruleset",
    "gh repo edit",
    "gh secret",
    "gh variable",
    "gh auth",
    "gh pr merge",
    "git publicar --completar",
    "git publicar --main",
]

# PG1 read-only allow commands (docs/8.0.0/spec.md).
PG1_ALLOW = [
    "gh run view",
    "gh run list",
    "gh pr checks",
    "gh pr view",
    "gh issue list",
    "gh issue view",
]


def load_permissions(path):
    """Parse a settings file and return its permissions lists.

    Parameters: path, absolute path of a settings.json file.
    Returns: dict with the "allow" and "deny" lists (a missing list becomes empty).
    Errors: raises json.JSONDecodeError when the file is not valid JSON, AssertionError when
    the file has no permissions object.
    """
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    permissions = data.get("permissions")
    if not isinstance(permissions, dict):
        raise AssertionError("no permissions object in " + path)
    return {"allow": list(permissions.get("allow", [])), "deny": list(permissions.get("deny", []))}


def prefix_entry(command):
    """Return the Claude Code prefix permission for a command.

    Parameters: command, the command text without the Bash wrapper (e.g. "gh run view").
    Returns: the string "Bash(<command>:*)".
    Errors: none.
    """
    return "Bash(" + command + ":*)"


class TestPermsGh(unittest.TestCase):
    """PG1 entries are present in prefix form, the template is valid JSON, no duplicates."""

    @classmethod
    def setUpClass(cls):
        """Load the tracked template permissions once for all tests."""
        cls.template = load_permissions(TEMPLATE)

    def test_template_is_valid_json(self):
        """The template parses as JSON and has non-empty allow and deny lists."""
        with open(TEMPLATE, encoding="utf-8") as handle:
            json.load(handle)
        self.assertTrue(self.template["deny"])
        self.assertTrue(self.template["allow"])

    def test_every_pg1_deny_entry_present(self):
        """Each PG1 deny command is in the deny list in prefix form."""
        for command in PG1_DENY:
            with self.subTest(command=command):
                self.assertIn(prefix_entry(command), self.template["deny"])

    def test_every_pg1_allow_entry_present(self):
        """Each PG1 allow command is in the allow list in prefix form."""
        for command in PG1_ALLOW:
            with self.subTest(command=command):
                self.assertIn(prefix_entry(command), self.template["allow"])

    def test_no_duplicate_entries(self):
        """No entry appears twice in the same allow or deny list."""
        for kind in ("allow", "deny"):
            with self.subTest(kind=kind):
                entries = self.template[kind]
                self.assertEqual(len(entries), len(set(entries)), "duplicate in " + kind)


if __name__ == "__main__":
    unittest.main()
