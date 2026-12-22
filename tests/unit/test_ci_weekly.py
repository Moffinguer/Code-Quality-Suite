"""Unit tests for the weekly full-history mode of flow.yml (FJ5).

python3 -m unittest tests.unit.test_ci_weekly -v
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "flow.yml")
TOOL = os.path.join(ROOT, "tools", "flow-baseline.py")
KNOWN = "::error title=history::commit abc1234567 old merge"
FRESH = "::error title=history::commit fff9999999 new merge"
SHA_A = "abc1234567" + "0" * 30
SHA_F = "fff9999999" + "0" * 30
CHECK = f"printf '%s\n' '{KNOWN}' '{FRESH}'; exit 1"


def _run(weekly, findings, baseline):
    """Run the baseline tool over a fake check.

    Args:
        weekly: True to export QS_FC_WEEKLY=1.
        findings: shell command that prints findings and exits.
        baseline: list of baseline entries.

    Returns:
        tuple: (exit code, output).
    """
    env = {k: v for k, v in os.environ.items() if k != "QS_FC_WEEKLY"}
    if weekly:
        env["QS_FC_WEEKLY"] = "1"
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "history-baseline.json")
        with open(path, "w", encoding="utf-8") as fh:
            json.dump({"generated_from": "0" * 40, "findings": baseline}, fh)
        proc = subprocess.run(
            [sys.executable, TOOL, "--baseline", path, "--", "bash", "-c", findings],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
    return proc.returncode, proc.stdout


class WeeklyBaselineTest(unittest.TestCase):
    """Behaviour of tools/flow-baseline.py."""

    def test_listed_is_notice_new_is_error(self):
        """A baselined finding becomes a notice; an unlisted one stays an error."""
        code, out = _run(True, CHECK, [{"sha": SHA_A, "check": "subject_max"}])
        self.assertIn("::notice title=history::commit abc1234567", out)
        self.assertIn("::error title=history::commit fff9999999", out)
        self.assertEqual(code, 1)

    def test_all_listed_passes(self):
        """When every finding is baselined the check passes."""
        code, out = _run(
            True, CHECK, [{"sha": SHA_A, "check": "files"}, {"sha": SHA_F, "check": "coauthor"}]
        )
        self.assertEqual(code, 0)
        self.assertNotIn("::error", out)

    def test_not_weekly_keeps_errors(self):
        """Without QS_FC_WEEKLY the baseline is ignored."""
        code, out = _run(
            False, CHECK, [{"sha": SHA_A, "check": "files"}, {"sha": SHA_F, "check": "coauthor"}]
        )
        self.assertEqual(code, 1)
        self.assertIn(KNOWN, out)


class BaselineMatchTest(unittest.TestCase):
    """The check field narrows the sha match only when the line names a check."""

    def test_check_narrows_when_recognisable(self):
        """A line naming files is not covered by a subject_max entry."""
        line = "::error::files: commit abc1234567 lacks a Files block"
        code, out = _run(True, f"echo '{line}'; exit 1", [{"sha": SHA_A, "check": "subject_max"}])
        self.assertEqual(code, 1)
        code, out = _run(True, f"echo '{line}'; exit 1", [{"sha": SHA_A, "check": "files"}])
        self.assertEqual(code, 0)
        self.assertIn("::notice::files", out)

    def test_whole_word_prefix(self):
        """A longer hex run that merely contains the prefix does not match."""
        line = "::error::commit abc12345678 bad"
        code, _ = _run(True, f"echo '{line}'; exit 1", [{"sha": SHA_A, "check": ""}])
        self.assertEqual(code, 1)


class WeeklyWorkflowTest(unittest.TestCase):
    """Structure of the weekly input in flow.yml."""

    def setUp(self):
        """Load the workflow."""
        with open(WORKFLOW, encoding="utf-8") as fh:
            self.text = fh.read()
        self.doc = yaml.safe_load(self.text)

    def test_weekly_input(self):
        """The workflow takes a boolean weekly input defaulting to false."""
        weekly = self.doc[True]["workflow_call"]["inputs"]["weekly"]
        self.assertEqual(weekly["type"], "boolean")
        self.assertFalse(weekly["default"])

    def test_signal_only_in_weekly_mode(self):
        """QS_FC_WEEKLY=1 is exported by one step that runs only when weekly is set."""
        steps = self.doc["jobs"]["flow"]["steps"]
        setters = [s for s in steps if "QS_FC_WEEKLY=1" in s.get("run", "")]
        self.assertEqual(len(setters), 1)
        self.assertEqual(setters[0]["if"], "${{ inputs.weekly }}")
        self.assertEqual(self.text.count("QS_FC_WEEKLY"), 1)

    def test_fetches_tags_and_ot_refs(self):
        """Weekly mode fetches every tag and refs/ot/*."""
        steps = self.doc["jobs"]["flow"]["steps"]
        run = next(s["run"] for s in steps if s.get("id") == "weekly")
        self.assertIn("refs/ot/*", run)
        self.assertIn("--tags", run)

    def test_checks_go_through_baseline_tool(self):
        """Every flow check runs through the baseline tool."""
        self.assertEqual(
            self.text.count("tools/flow-baseline.py -- bash scripts/ci-flow-check.sh"), 6
        )


if __name__ == "__main__":
    unittest.main()
