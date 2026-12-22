"""The ruff linter defaults keep the community groups and the unittest carve-outs."""

import json
import unittest
from pathlib import Path

REGISTRY = Path(__file__).resolve().parents[2] / "registry" / "registry.json"


def ruff_lint_defaults():
    """Return the `lint` defaults of the ruff tool from the generated registry.

    Returns: the dict under defaults.lint. Raises KeyError if ruff is missing.
    """
    data = json.loads(REGISTRY.read_text(encoding="utf-8"))
    return data["tools"]["ruff"]["defaults"]["lint"]


class RuffDefaultsTest(unittest.TestCase):
    """Guards the standard-level ruff ruleset."""

    def test_community_groups_selected(self):
        """RUF, C4, PT, A and RET join the original groups."""
        select = ruff_lint_defaults()["select"]
        for group in ("E", "F", "B", "UP", "SIM", "RUF", "C4", "PT", "A", "RET"):
            self.assertIn(group, select)

    def test_unittest_style_not_forced_to_pytest(self):
        """PT009/PT027 stay ignored so unittest suites do not drown in findings."""
        ignore = ruff_lint_defaults()["ignore"]
        self.assertIn("PT009", ignore)
        self.assertIn("PT027", ignore)


if __name__ == "__main__":
    unittest.main()
