"""commit.forbidden_coauthors: default list, validation and schema (spec 8.0.0 MC3)."""

import copy
import json
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402

WANT = [
    "Claude",
    "Anthropic",
    "GPT",
    "OpenAI",
    "Copilot",
    "Gemini",
    "Aider",
    "Codex",
    "*@anthropic.com",
    "*@openai.com",
]


class ForbiddenCoauthorsTest(unittest.TestCase):
    """The key exists with the agreed default and is validated."""

    def test_default_list(self):
        """The built-in default equals the spec list."""
        self.assertEqual(policy.DEFAULTS["commit"]["forbidden_coauthors"], WANT)

    def test_schema_default_matches(self):
        """The generated schema carries the same default."""
        path = os.path.join(ROOT, "schema", "quality-rules.schema.json")
        with open(path, encoding="utf-8") as fh:
            props = json.load(fh)["properties"]["commit"]["properties"]
        self.assertEqual(props["forbidden_coauthors"]["default"], WANT)

    def _errors(self, value):
        """Validate the commit section with the given forbidden_coauthors value.

        Args:
            value: the value to set.

        Returns:
            list[str]: messages mentioning forbidden_coauthors.
        """
        com = copy.deepcopy(policy.DEFAULTS["commit"])
        com["forbidden_coauthors"] = value
        return [e for e in policy._validate_commit(com) if "forbidden_coauthors" in e]

    def test_valid_values(self):
        """A list of strings, even empty, is accepted."""
        self.assertEqual(self._errors(["Bot"]), [])
        self.assertEqual(self._errors([]), [])

    def test_bad_types(self):
        """Non-lists and non-string or empty items are rejected."""
        for bad in ("Claude", 3, [1], [""], None):
            self.assertEqual(len(self._errors(bad)), 1, bad)


if __name__ == "__main__":
    unittest.main()
