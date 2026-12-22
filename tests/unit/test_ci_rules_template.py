"""Unit tests for the CI rules template against the schema and the drift tool (G8).

python3 -m unittest tests.unit.test_ci_rules_template -v
"""

import importlib.util
import json
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402

TEMPLATE = os.path.join(
    ROOT, "ai-template", ".agents", "skills", "ci-rules", "templates", "github.quality-rules.json"
)
SCHEMA = os.path.join(ROOT, "schema", "quality-rules.schema.json")
TRACKED = os.path.join(ROOT, ".github", "quality-rules.json")


def _load(path):
    """Return the parsed JSON of a UTF-8 file."""
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def _drift_module():
    """Import tools/ci-rules-drift.py (its name has a dash) as a module."""
    spec = importlib.util.spec_from_file_location(
        "ci_rules_drift", os.path.join(ROOT, "tools", "ci-rules-drift.py")
    )
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class CiRulesTemplateTest(unittest.TestCase):
    """The template is valid, drift free and equals the tracked file."""

    def test_schema_branches_keys(self):
        """Every key of the template is declared in the schema branches section."""
        schema = _load(SCHEMA)
        props = schema["properties"]["branches"]["properties"]
        for key, value in _load(TEMPLATE)["branches"].items():
            self.assertIn(key, props)
            if "enum" in props[key]:
                self.assertIn(value, props[key]["enum"])

    def test_policy_validates(self):
        """policy.validate accepts the template."""
        self.assertEqual(policy.validate(_load(TEMPLATE)), [])

    def test_no_weakening(self):
        """The drift tool finds nothing to justify in the template."""
        out = []
        _drift_module().walk(_load(TEMPLATE), "", out)
        self.assertEqual(out, [])

    def test_equals_tracked_file(self):
        """The template is what the repository's own tracked CI rules file holds.

        A branches key justified by "<key>_why" is a temporary exception of this repository.
        """
        template, tracked = _load(TEMPLATE), _load(TRACKED)
        for key in [k[: -len("_why")] for k in tracked["branches"] if k.endswith("_why")]:
            template["branches"].pop(key, None)
            tracked["branches"].pop(key, None)
            tracked["branches"].pop(key + "_why")
        self.assertEqual(template, tracked)


if __name__ == "__main__":
    unittest.main()
