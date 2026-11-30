"""Static checks of .github/workflows/quality.yml (GJ1)."""

import os
import re
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATH = os.path.join(ROOT, ".github", "workflows", "quality.yml")


def _text():
    """Return the workflow text.

    Returns:
        The content of quality.yml.
    Raises:
        OSError: when the file is missing.
    """
    with open(PATH, encoding="utf-8") as handle:
        return handle.read()


class QualityWorkflow(unittest.TestCase):
    """Checks the contract of the quality workflow."""

    def test_inputs(self):
        """GJ1: reusable with the two inputs and their defaults."""
        data = yaml.safe_load(_text())
        call = data[True]["workflow_call"]["inputs"]
        self.assertEqual(call["rules-file"]["default"], ".github/quality-rules.json")
        self.assertIs(call["full-scan-blocking"]["default"], False)
        self.assertEqual(call["full-scan-blocking"]["type"], "boolean")

    def test_hardening(self):
        """Read-only token, timeout, SHA-pinned actions, no secrets."""
        data = yaml.safe_load(_text())
        self.assertEqual(data["permissions"], {"contents": "read"})
        job = data["jobs"]["quality"]
        self.assertIn("timeout-minutes", job)
        for step in job["steps"]:
            if "uses" in step:
                self.assertRegex(step["uses"], r"@[0-9a-f]{40}$")
        self.assertIsNone(re.search(r"secrets\.", _text()))

    def test_calls_push_check(self):
        """The gate runs ci-check.sh --push and uses the buildx cache."""
        text = _text()
        self.assertIn("ci-check.sh --push", text)
        self.assertIn("setup-buildx-action", text)
        self.assertIn("type=gha", text)


if __name__ == "__main__":
    unittest.main()
