"""Unit tests for branches.main (the production branch name).

python3 -m unittest discover -s tests/unit -v
"""

import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402


class MainKeyTests(unittest.TestCase):
    """Default, export and validation of branches.main."""

    def test_default(self):
        """The default is main, validates and is exported."""
        self.assertEqual(policy.DEFAULTS["branches"]["main"], "main")
        self.assertFalse([e for e in policy.validate({}) if "branches.main" in e])
        self.assertIn("QS_BR_MAIN='main'\n", policy.shell_env({}))

    def test_custom_value_exported(self):
        """A custom production branch validates and is exported."""
        data = {"branches": {"main": "prod/live"}}
        self.assertFalse([e for e in policy.validate(data) if "branches.main" in e])
        self.assertIn("QS_BR_MAIN='prod/live'\n", policy.shell_env(data))

    def test_invalid_values(self):
        """Empty, non-string and malformed names are refused."""
        for v in ("", "a b", "-x", "a..b", "x/", 1, None):
            errs = policy.validate({"branches": {"main": v}})
            self.assertTrue([e for e in errs if "branches.main" in e], v)


if __name__ == "__main__":
    unittest.main()
