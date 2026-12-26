"""Unit tests for the caller workflow ci.yml and its plan tool (FJ1, FJ7).

python3 -m unittest tests.unit.test_ci_events -v
"""

import importlib.util
import json
import os
import subprocess
import sys
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "ci.yml")
SETTINGS = os.path.join(ROOT, ".github", "repo-settings.json")
TOOL = os.path.join(ROOT, "tools", "ci-plan.py")
EVENTS = os.path.join(ROOT, "tests", "unit", "fixtures", "gh-events")
REPO = "acme/suite"
SHA = "9" * 40
A, B, C = "1" * 40, "2" * 40, "3" * 40

# fixture -> (event name, expected plan values; unlisted keys keep their default below)
DEFAULTS = {
    "pr_base": "",
    "fork": "false",
    "forced": "false",
    "nothing_new": "false",
    "flow_run": "true",
    "quality_run": "true",
}
CASES = {
    "push_new_branch": (
        "push",
        {"ref": "refs/heads/8.0.0/12345/login", "before": "", "after": A},
    ),
    "push_update": (
        "push",
        {"ref": "refs/heads/8.0.0/12345/login", "before": A, "after": B},
    ),
    "push_force": (
        "push",
        {"ref": "refs/heads/8.0.0/12345/login", "before": B, "after": C, "forced": "true"},
    ),
    "push_tag": ("push", {"ref": "refs/tags/8.0.0", "before": "", "after": A}),
    "delete_branch": (
        "delete",
        {"ref": "refs/heads/8.0.0/12345/login", "before": "", "after": SHA, "quality_run": "false"},
    ),
    "pr": (
        "pull_request",
        {"ref": "refs/heads/8.0.0/12345/login", "before": A, "after": B, "pr_base": "develop"},
    ),
    "pr_fork": (
        "pull_request",
        {
            "ref": "refs/heads/feature",
            "before": A,
            "after": B,
            "pr_base": "develop",
            "fork": "true",
        },
    ),
    "pr_bot": (
        "pull_request",
        {
            "ref": "refs/heads/dependabot/pip/pyyaml-6.1",
            "before": A,
            "after": B,
            "pr_base": "develop",
            "fork": "true",
        },
    ),
}


def _tool():
    """Load tools/ci-plan.py as a module.

    Returns:
        module: the loaded plan tool. Raises OSError when the file is missing.
    """
    spec = importlib.util.spec_from_file_location("ci_plan", TOOL)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _workflow():
    """Parse ci.yml.

    Returns:
        dict: the parsed workflow. Raises OSError or yaml.YAMLError when unreadable.
    """
    with open(WORKFLOW, encoding="utf-8") as handle:
        return yaml.safe_load(handle)


class PlanEventsTest(unittest.TestCase):
    """The plan of each stored event fixture (FJ1)."""

    def _plan(self, name, event_name):
        """Run the tool function on one fixture.

        Args:
            name: fixture file name without .json.
            event_name: the GitHub event name that carries it.
        Returns:
            dict: the plan.
        """
        with open(os.path.join(EVENTS, name + ".json"), encoding="utf-8") as handle:
            event = json.load(handle)
        return _tool().plan_for(event_name, event, REPO, SHA, "refs/heads/develop")

    def test_eight_fixtures_give_their_ranges(self):
        """New branch, update, force, tag, delete, PR, fork PR and bot PR."""
        self.assertEqual(len(CASES), 8)
        for name, (event_name, expected) in CASES.items():
            with self.subTest(fixture=name):
                self.assertEqual(self._plan(name, event_name), {**DEFAULTS, **expected})

    def test_push_without_new_commit_is_nothing_new(self):
        """before == after: the fast path skips flow, quality and selftest."""
        plan = _tool().plan_for(
            "push", {"ref": "refs/heads/x", "before": A, "after": A}, REPO, SHA, ""
        )
        self.assertEqual(plan["nothing_new"], "true")
        self.assertEqual((plan["flow_run"], plan["quality_run"]), ("false", "false"))

    def test_schedule_and_dispatch_run_everything_on_the_sha(self):
        """No payload commit: the range is the checked-out sha on the run ref."""
        for event_name in ("schedule", "workflow_dispatch"):
            plan = _tool().plan_for(event_name, {}, REPO, SHA, "refs/heads/main")
            self.assertEqual(
                (plan["ref"], plan["before"], plan["after"]), ("refs/heads/main", "", SHA)
            )
            self.assertEqual((plan["flow_run"], plan["quality_run"]), ("true", "true"))

    def test_deleted_push_runs_flow_only(self):
        """A push event with deleted=true has no commit: flow judges it, quality does not run."""
        event = {"ref": "refs/tags/1.0.0", "before": A, "after": "0" * 40, "deleted": True}
        plan = _tool().plan_for("push", event, REPO, SHA, "")
        self.assertEqual((plan["flow_run"], plan["quality_run"]), ("true", "false"))

    def test_malformed_event_is_refused(self):
        """A push without commits raises ValueError."""
        with self.assertRaises(ValueError):
            _tool().plan_for("push", {}, REPO, SHA, "")

    def test_cli_prints_key_value_lines(self):
        """The command line reads the event file and prints GITHUB_OUTPUT lines."""
        done = subprocess.run(
            [
                sys.executable,
                "-I",
                TOOL,
                "--event-name",
                "push",
                "--event-path",
                os.path.join(EVENTS, "push_update.json"),
                "--repository",
                REPO,
                "--sha",
                SHA,
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        lines = done.stdout.splitlines()
        self.assertIn(f"before={A}", lines)
        self.assertIn(f"after={B}", lines)
        self.assertIn("nothing_new=false", lines)

    def test_cli_unreadable_event_exits_2(self):
        """A missing event file is exit code 2, not a traceback."""
        done = subprocess.run(
            [sys.executable, "-I", TOOL, "--event-name", "push", "--event-path", "/nonexistent"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(done.returncode, 2)


class CallerWorkflowTest(unittest.TestCase):
    """Structure of ci.yml (FJ1, FJ7)."""

    def test_contexts_equal_required_checks(self):
        """FJ7: the contexts of plan, flow, quality and selftest are the required checks."""
        doc = _workflow()
        with open(SETTINGS, encoding="utf-8") as handle:
            required = json.load(handle)["required_checks"]
        contexts = [f"{doc['name']} / {job}" for job in ("plan", "flow", "quality", "selftest")]
        self.assertEqual(contexts, required)
        for job in ("plan", "flow", "quality", "selftest", "notify"):
            self.assertIn(job, doc["jobs"])

    def test_triggers_and_no_path_filters(self):
        """Push (branches and tags), PR, delete, schedule and dispatch; never a paths filter."""
        on = _workflow()[True]
        self.assertEqual(
            sorted(on), ["delete", "pull_request", "push", "schedule", "workflow_dispatch"]
        )
        self.assertEqual(on["push"]["branches"], ["**"])
        self.assertEqual(on["push"]["tags"], ["**"])
        for trigger in on.values():
            if isinstance(trigger, dict):
                self.assertNotIn("paths", trigger)
                self.assertNotIn("paths-ignore", trigger)

    def test_concurrency_per_ref_never_cancels(self):
        """The group is per ref and a run is never cancelled."""
        concurrency = _workflow()["concurrency"]
        self.assertIn("github.ref", concurrency["group"])
        self.assertIs(concurrency["cancel-in-progress"], False)

    def test_delete_checks_only_tags_and_protected_branches(self):
        """Other branch deletions start no job; a bulk delete does not share one group."""
        doc = _workflow()
        wanted = (
            "github.event_name != 'delete'",
            "github.event.ref_type == 'tag'",
            "github.event.ref == 'develop'",
            "github.event.ref == 'main'",
            "endsWith(github.event.ref, '/ORIGINAL')",
        )
        self.assertEqual(doc["jobs"]["plan"]["if"].split(" || "), list(wanted))
        self.assertIn("needs.plan.result != 'skipped'", doc["jobs"]["notify"]["if"])
        self.assertIn("github.event.ref || github.ref", doc["concurrency"]["group"])

    def test_notify_always_runs_and_watches_the_jobs(self):
        """notify runs even when others fail and has the only issues: write."""
        jobs = _workflow()["jobs"]
        notify = jobs["notify"]
        self.assertIn("always()", notify["if"])
        self.assertEqual(
            sorted(notify["needs"]),
            ["flow", "flow_weekly_main", "flow_weekly_mainline", "plan", "quality", "selftest"],
        )
        self.assertEqual(notify["permissions"], {"contents": "read", "issues": "write"})
        for name, job in jobs.items():
            if name != "notify":
                self.assertNotIn("permissions", job)

    def test_flow_gets_the_planned_range(self):
        """The flow job passes ref, before, after and pr-base from plan."""
        flow = _workflow()["jobs"]["flow"]
        self.assertEqual(sorted(flow["with"]), ["after", "before", "pr-base", "ref"])
        for value in flow["with"].values():
            self.assertIn("needs.plan.outputs.", value)

    def test_schedule_plans_two_weekly_calls_and_no_push_flow(self):
        """Schedule: two weekly:true calls (mainline, main); the per-push flow job is skipped."""
        jobs = _workflow()["jobs"]
        for name, key in (("flow_weekly_mainline", "mainline"), ("flow_weekly_main", "main")):
            job = jobs[name]
            self.assertEqual(job["if"], "github.event_name == 'schedule'")
            self.assertEqual(job["uses"].split(" ")[0], "./.github/workflows/flow.yml")
            self.assertIs(job["with"]["weekly"], True)
            self.assertIn(f"needs.plan.outputs.{key} }}}}", job["with"]["ref"])
            self.assertIn(f"needs.plan.outputs.{key}_sha", job["with"]["after"])
        self.assertIn("!= 'schedule'", jobs["flow"]["if"])
        self.assertNotIn("weekly", jobs["flow"]["with"])
        steps = jobs["plan"]["steps"]
        weekly = next(s for s in steps if s.get("id") == "weekly")
        self.assertEqual(weekly["if"], "github.event_name == 'schedule'")
        self.assertIn("branches", weekly["run"])
        self.assertIn("develop", weekly["run"])

    def test_push_and_pr_plans_keep_the_flow_job(self):
        """Push and PR still plan flow_run true, so the per-push flow job runs."""
        for name in ("push_update", "pr"):
            with open(os.path.join(EVENTS, name + ".json"), encoding="utf-8") as handle:
                event = json.load(handle)
            event_name = "pull_request" if name == "pr" else "push"
            plan = _tool().plan_for(event_name, event, REPO, SHA, "")
            self.assertEqual(plan["flow_run"], "true")


if __name__ == "__main__":
    unittest.main()
