"""Checks of the platform matrix of selftest.yml and of tests/hooks/portable.list (PL1-PL3)."""

import os
import re
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "selftest.yml")
PORTABLE = os.path.join(ROOT, "tests", "hooks", "portable.list")
CASES = os.path.join(ROOT, "tests", "hooks", "cases")


def _jobs():
    """Load the jobs of the selftest workflow.

    Returns:
        dict: job id to job definition.
    Raises:
        OSError: when the file is missing.
    """
    with open(WORKFLOW, encoding="utf-8") as handle:
        return yaml.safe_load(handle)["jobs"]


def _listed():
    """Read the case names of portable.list.

    Returns:
        list: names without comments and blank lines.
    Raises:
        OSError: when the file is missing.
    """
    with open(PORTABLE, encoding="utf-8") as handle:
        return [ln.strip() for ln in handle if ln.strip() and not ln.startswith("#")]


class PlatformMatrixTest(unittest.TestCase):
    """Structure of the matrix and of the aggregator job."""

    def test_matrix_systems(self):
        """Windows and macOS run the matrix; Linux keeps its own full job."""
        jobs = _jobs()
        self.assertEqual(
            jobs["portable"]["strategy"]["matrix"]["os"], ["windows-latest", "macos-latest"]
        )
        self.assertEqual(jobs["linux"]["runs-on"], "ubuntu-latest")

    def test_linux_parts_cover_every_case(self):
        """The parts of the Linux job go from 1 to the total that the hooks step declares."""
        linux = _jobs()["linux"]
        parts = linux["strategy"]["matrix"]["part"]
        self.assertEqual(parts, list(range(1, len(parts) + 1)))
        step = next(step for step in linux["steps"] if step.get("name") == "Hooks suite")
        self.assertEqual(step["env"]["HOOK_PART"], "${{ matrix.part }}/" + str(len(parts)))

    def test_only_weekly_tags_and_dispatch(self):
        """The matrix never runs on a branch push or a pull request."""
        cond = " ".join(_jobs()["portable"]["if"].split())
        self.assertEqual(
            cond,
            "github.event_name == 'schedule' || github.event_name == 'workflow_dispatch' || "
            "(github.event_name == 'push' && github.ref_type == 'tag')",
        )

    def test_aggregator_keeps_the_check_name(self):
        """The job `selftest` waits for both jobs, always runs and accepts a skipped matrix."""
        job = _jobs()["selftest"]
        self.assertEqual(sorted(job["needs"]), ["linux", "portable"])
        self.assertIn("always()", job["if"])
        run = job["steps"][0]["run"]
        self.assertIn('[ "$LINUX" = success ] || exit 1', run)
        self.assertIn('[ "$PORTABLE" = skipped ]', run)

    def test_bash_5_on_macos_first(self):
        """macOS installs bash from Homebrew before anything else."""
        first = _jobs()["portable"]["steps"][0]
        self.assertEqual(first["if"], "runner.os == 'macOS'")
        self.assertIn("brew install bash", first["run"])

    def test_hardening(self):
        """Every job has a timeout and every external action is pinned by sha."""
        for name, job in _jobs().items():
            self.assertIn("timeout-minutes", job, name)
            for step in job["steps"]:
                if "uses" in step:
                    self.assertRegex(step["uses"], r"@[0-9a-f]{40}$")

    def test_portable_runs_units_and_listed_cases(self):
        """The matrix runs the unit tests and the cases of portable.list."""
        text = "\n".join(step.get("run", "") for step in _jobs()["portable"]["steps"])
        self.assertIn("unittest discover -s tests/unit", text)
        self.assertIn("tests/hooks/portable.list", text)


class PortableListTest(unittest.TestCase):
    """Content of portable.list."""

    def test_entries_exist_once_and_sorted(self):
        """Each entry is a case file, listed once, in name order."""
        names = _listed()
        self.assertEqual(names, sorted(set(names)))
        for name in names:
            self.assertTrue(os.path.isfile(os.path.join(CASES, name + ".sh")), name)

    def test_excluded_cases_have_a_reason(self):
        """PL3: every case that is not listed is named in a comment with its reason."""
        with open(PORTABLE, encoding="utf-8") as handle:
            comments = "".join(ln for ln in handle if ln.startswith("#"))
        listed = set(_listed())
        for file in sorted(os.listdir(CASES)):
            name, ext = os.path.splitext(file)
            if ext == ".sh" and name not in listed:
                self.assertRegex(comments, rf"(?m)^# {re.escape(name)}: \S", name)


if __name__ == "__main__":
    unittest.main()
