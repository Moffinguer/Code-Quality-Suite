"""Unit tests for the reusable flow workflow (FJ2, FJ3, FJ4).

python3 -m unittest tests.unit.test_ci_flow_yml -v
"""

import os
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "flow.yml")
CHECKS = ["names", "messages", "history", "tags", "specials", "develop"]
CHECKER_FILES = [
    "scripts/flow-check",
    "scripts/ci-",
    "hooks/",
    r"\.github/workflows/",
    r"\.github/quality-rules\.json",
    r"tools/ci-rules-drift\.py",
]


def _load():
    """Return the parsed workflow and its raw text.

    Returns:
        tuple: (parsed mapping, raw text). Raises OSError or yaml.YAMLError when unreadable.
    """
    with open(WORKFLOW, encoding="utf-8") as fh:
        text = fh.read()
    return yaml.safe_load(text), text


def _steps():
    """Return the steps of the single flow job."""
    return _load()[0]["jobs"]["flow"]["steps"]


class FlowWorkflowTest(unittest.TestCase):
    """Structure of flow.yml."""

    def test_reusable_with_inputs(self):
        """The workflow is callable, takes the event range and has one job."""
        doc, _ = _load()
        inputs = doc[True]["workflow_call"]["inputs"]
        for name in ("ref", "before", "after", "pr-base"):
            self.assertIn(name, inputs)
        self.assertEqual(list(doc["jobs"]), ["flow"])

    def test_check_steps_in_order(self):
        """names, messages, history, tags, develop are separate steps in this order."""
        found = []
        for step in _steps():
            run = step.get("run", "")
            for check in CHECKS:
                if f"ci-flow-check.sh {check} " in run:
                    found.append(check)
                    self.assertEqual(step["env"]["QS_CI_FORMAT"], "github")
                    self.assertEqual(step["if"], "${{ !cancelled() }}")
        self.assertEqual(found, CHECKS)

    def test_summary_last(self):
        """The summary is the last step, always runs and reports every check."""
        last = _steps()[-1]
        self.assertEqual(last["name"], "Summary")
        self.assertEqual(last["if"], "${{ always() }}")
        for check in CHECKS:
            self.assertIn(f"steps.{check}.outcome", str(last["env"]))

    def test_fork_rule(self):
        """Fork and bot PRs set QS_PR_FORK and must target develop."""
        steps = {s.get("id"): s for s in _steps()}
        ctx = steps["context"]["run"]
        self.assertIn("!= develop", ctx)
        self.assertIn("dependabot/*", ctx)
        self.assertIn('*"[bot]"', ctx)
        self.assertIn("steps.context.outputs.external", steps["messages"]["env"]["QS_PR_FORK"])

    def test_checker_file_warning_and_drift(self):
        """The warning lists the checker files; G8 runs the drift tool."""
        text = _load()[1]
        self.assertIn("::warning", text)
        for path in CHECKER_FILES:
            self.assertIn(path, text)
        self.assertIn("python3 tools/ci-rules-drift.py", text)


if __name__ == "__main__":
    unittest.main()
