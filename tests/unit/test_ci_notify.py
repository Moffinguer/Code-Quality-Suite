"""Unit tests for the reusable notify workflow (FJ6).

python3 -m unittest discover -s tests/unit -v
"""

import os
import re
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "notify.yml")


def _load():
    """Return the parsed workflow and its raw text."""
    with open(WORKFLOW, encoding="utf-8") as fh:
        text = fh.read()
    return yaml.safe_load(text), text


def _evaluate(condition, ctx):
    """Evaluate a small GitHub expression (==, !=, !, &&, ||, parens, strings) over a flat dict.

    Parameters: the expression text and a dict of dotted context names to values (missing = None).
    Returns the Python truth value. Raises ValueError on an unsupported token.
    """

    def name(match):
        return f"ctx.get({match.group(0)!r})"

    expr = " ".join(condition.split())
    parts = re.split(r"('[^']*')", expr)
    out = []
    for part in parts:
        if part.startswith("'"):
            out.append(part)
            continue
        text = part.replace("&&", " and ").replace("||", " or ")
        text = re.sub(r"!(?!=)", " not ", text)
        out.append(re.sub(r"\b(?:github|inputs)(?:\.\w+)+", name, text))
    code = "".join(out)
    if re.search(r"__|import|\bexec\b", code):
        raise ValueError(code)
    return bool(eval(code, {"__builtins__": {}}, {"ctx": ctx}))  # noqa: S307


def _ctx(result="failure", event="push", ref="refs/heads/develop", ref_type="branch", fork=False):
    """Build a context fixture for one event."""
    return {
        "inputs.result": result,
        "github.event_name": event,
        "github.ref": ref,
        "github.ref_type": ref_type,
        "github.event.repository.fork": fork,
    }


class NotifyWorkflowTests(unittest.TestCase):
    """Job conditions, permissions and pinning of notify.yml."""

    def setUp(self):
        """Load the workflow once per test."""
        self.wf, self.text = _load()
        self.job = self.wf["jobs"]["notify"]

    def test_condition_table(self):
        """The job runs only for red runs on develop, main, tags and schedule; never PR or fork."""
        table = [
            (_ctx(), True),
            (_ctx(ref="refs/heads/main"), True),
            (_ctx(ref="refs/tags/1.0.0", ref_type="tag"), True),
            (_ctx(event="schedule", ref="refs/heads/develop"), True),
            (_ctx(event="schedule", ref="refs/heads/x"), True),
            (_ctx(result="success"), False),
            (_ctx(result="cancelled"), False),
            (_ctx(event="pull_request"), False),
            (_ctx(event="pull_request_target"), False),
            (_ctx(fork=True), False),
            (_ctx(ref="refs/heads/feature/x"), False),
        ]
        for ctx, expected in table:
            with self.subTest(ctx=ctx):
                self.assertEqual(_evaluate(self.job["if"], ctx), expected)

    def test_issues_write_only_on_job(self):
        """Workflow level is read-only; issues: write appears once, on the job."""
        self.assertEqual(self.wf["permissions"], {"contents": "read"})
        self.assertEqual(self.job["permissions"]["issues"], "write")
        self.assertEqual(len(re.findall(r"issues:\s*write", self.text)), 1)

    def test_label_comment_and_fallback(self):
        """Label ci-red, comment on repeat, provider first, gh issue create fallback."""
        step = self.job["steps"][1]["run"]
        for needle in (
            "ci-red",
            "gh issue comment",
            "gh issue create",
            "scripts/forge/github-issues.sh",
        ):
            self.assertIn(needle, step)

    def test_no_secrets_and_pinned_actions(self):
        """No secrets. reference; every action pinned by a 40-char SHA."""
        self.assertNotIn("secrets.", self.text)
        for use in re.findall(r"uses:\s*(\S+)", self.text):
            self.assertRegex(use, r"@[0-9a-f]{40}$")

    def test_reusable_input(self):
        """The workflow is callable and takes the result input."""
        triggers = self.wf.get("on", self.wf.get(True))
        self.assertIn("result", triggers["workflow_call"]["inputs"])


if __name__ == "__main__":
    unittest.main()
