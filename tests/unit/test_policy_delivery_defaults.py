"""Defaults of branches.delivery: shell library, engine, schema and the repository rules agree.

python3 -m unittest discover -s tests/unit -v
"""

import copy
import json
import os
import shutil
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402

LIB = os.path.join(ROOT, "scripts", "git-flow-lib.sh").replace("\\", "/")
RULES = os.path.join(ROOT, ".github", "quality-rules.json")
SCHEMA = os.path.join(ROOT, "schema", "quality-rules.schema.json")


def load_json(path):
    """Read a JSON file as UTF-8.

    Arguments: path (str): the file to read.
    Returns: object: the parsed document.
    Errors: OSError and ValueError propagate to the test that asked for the file.
    """
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


class DeliveryDefaultsTest(unittest.TestCase):
    """The default of branches.delivery is the same in every place that states it."""

    @unittest.skipUnless(shutil.which("bash"), "bash is required")
    def test_shell_default_matches_engine(self):
        """qs_policy_defaults exports QS_BR_DELIVERY equal to the engine default."""
        res = subprocess.run(
            ["bash", "-c", f'. "{LIB}"; qs_policy_defaults; printf "%s" "$QS_BR_DELIVERY"'],
            capture_output=True,
            check=True,
        )
        shell = res.stdout.decode("utf-8")
        self.assertEqual(shell, policy.DEFAULTS["branches"]["delivery"])
        self.assertEqual(shell, "auto")

    def test_schema_default_and_values_match_engine(self):
        """The schema enum and default for branches.delivery are the engine ones."""
        prop = load_json(SCHEMA)["properties"]["branches"]["properties"]["delivery"]
        self.assertEqual(prop["default"], policy.DEFAULTS["branches"]["delivery"])
        self.assertEqual(sorted(prop["enum"]), sorted(policy.DELIVERIES))

    def test_repo_rules_validate(self):
        """The repository rules file has no validation error and only schema keys in branches."""
        data = copy.deepcopy(load_json(RULES))
        self.assertEqual(policy.validate(data), [])
        schema_keys = load_json(SCHEMA)["properties"]["branches"]["properties"]
        # why: a "why" or "<key>_why" sibling explains a value for the drift tool (G8)
        keys = [k for k in data["branches"] if k != "why" and not k.endswith("_why")]
        unknown = sorted(k for k in keys if k not in schema_keys)
        self.assertEqual(unknown, [], "branches keys missing from the schema")
        self.assertIn(data["branches"].get("delivery", "auto"), policy.DELIVERIES)


if __name__ == "__main__":
    unittest.main()
