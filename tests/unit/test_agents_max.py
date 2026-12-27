"""The agents.max key of the rules file: default, validation, upgrade and schema."""

import json
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402
import rules  # noqa: E402

SCHEMA = os.path.join(ROOT, "schema", "quality-rules.schema.json")


class AgentsMaxTest(unittest.TestCase):
    """agents.max is an integer of 1 or more, 4 when unset."""

    def test_default_is_four(self):
        """A file without the key gets 4, and the upgrade writes it."""
        self.assertEqual(policy.get({}, "agents"), {"max": 4})
        data = {}
        self.assertIn("agents", policy.populate(data))
        self.assertEqual(data["agents"], {"max": 4})

    def test_upgrade_completes_an_empty_section_and_keeps_a_value(self):
        """populate adds agents.max to an empty section and never overwrites it."""
        data = {"agents": {}}
        self.assertIn("agents.max", policy.populate(data))
        data = {"agents": {"max": 12}}
        policy.populate(data)
        self.assertEqual(data["agents"]["max"], 12)

    def test_valid_values(self):
        """One and large numbers are accepted."""
        for val in (1, 4, 12):
            self.assertEqual(policy.validate({"agents": {"max": val}}), [])

    def test_invalid_values(self):
        """Zero, negatives, other types and a non-object section are refused."""
        for val in (0, -1, 1.5, "4", True, None):
            errors = policy.validate({"agents": {"max": val}})
            self.assertEqual(len(errors), 1, val)
            self.assertIn("agents.max", errors[0])
        self.assertIn("agents: must be an object", policy.validate({"agents": 4}))

    def test_known_top_level_key(self):
        """The rules validation no longer warns that the key is unknown."""
        _, warnings = rules.validate({"agents": {"max": 2}}, None)
        self.assertEqual([w for w in warnings if w.startswith("agents")], [])

    def test_schema(self):
        """The generated schema holds the same default and minimum."""
        with open(SCHEMA, encoding="utf-8") as fh:
            prop = json.load(fh)["properties"]["agents"]["properties"]["max"]
        self.assertEqual((prop["type"], prop["minimum"], prop["default"]), ("integer", 1, 4))


if __name__ == "__main__":
    unittest.main()
