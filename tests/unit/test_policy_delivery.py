"""Unit tests for branches.delivery (auto | pr | push).

python3 -m unittest discover -s tests/unit -v
"""

import copy
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402


class DeliveryTests(unittest.TestCase):
    """Validation, export and populate of branches.delivery."""

    def test_default_and_valid_values(self):
        """The default is auto; auto, pr and push validate."""
        self.assertEqual(policy.DEFAULTS["branches"]["delivery"], "auto")
        for v in ("auto", "pr", "push"):
            errs = policy.validate({"branches": {"delivery": v}})
            self.assertFalse([e for e in errs if "delivery" in e], v)

    def test_invalid_values(self):
        """Other values are reported."""
        for v in ("", "merge", 1, None):
            errs = policy.validate({"branches": {"delivery": v}})
            self.assertTrue([e for e in errs if "branches.delivery" in e], v)

    def test_export_line(self):
        """shell_env exports QS_BR_DELIVERY, default and configured."""
        self.assertIn("QS_BR_DELIVERY='auto'\n", policy.shell_env({}))
        self.assertIn("QS_BR_DELIVERY='pr'\n", policy.shell_env({"branches": {"delivery": "pr"}}))

    def test_populate_adds_silently(self):
        """An old file gets the key from populate and migrate prints no notice for it."""
        data = copy.deepcopy(policy.DEFAULTS)
        del data["branches"]["delivery"]
        self.assertEqual(policy.populate(data), ["branches.delivery"])
        self.assertEqual(data["branches"]["delivery"], "auto")
        old = copy.deepcopy(policy.DEFAULTS)
        del old["branches"]["delivery"]
        self.assertFalse([m for m in policy.migrate(old) if "delivery" in m])


if __name__ == "__main__":
    unittest.main()
