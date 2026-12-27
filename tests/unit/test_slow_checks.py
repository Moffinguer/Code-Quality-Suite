"""Slow checks (engine/slow_checks.py): settings, search of inputs and the result of each check.

No tool runs here and nothing reaches the network: run_tool is replaced by a stub.
"""

import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(
    0,
    os.path.join(
        os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "engine"
    ),
)

import policy as P  # noqa: N812
import slow_checks as S  # noqa: N812


def rules(**slow):
    """Rules data with a slow_checks section.

    Args:
        **slow: keys of the section.

    Returns:
        dict: the data.
    """
    return {"slow_checks": slow}


def settings(**slow):
    """Effective slow_checks settings.

    Args:
        **slow: keys of the section.

    Returns:
        dict: the settings.
    """
    return P.get(rules(**slow), "slow_checks")


class Repo(unittest.TestCase):
    """A temporary folder that stands for a repository."""

    def setUp(self):
        """Create the folder and clear the variables of a run."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name.replace("\\", "/")
        clean = {k: v for k, v in os.environ.items() if not k.startswith("QS_")}
        patch = mock.patch.dict(os.environ, clean, clear=True)
        patch.start()
        self.addCleanup(patch.stop)

    def write(self, rel, text=""):
        """Write a file of the repository.

        Args:
            rel: its path.
            text: its content.

        Returns:
            str: the full path.
        """
        path = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        return path


class Settings(unittest.TestCase):
    """The slow_checks section and the plan made from it."""

    def test_off_by_default(self):
        """Nothing is planned without the setting."""
        self.assertEqual(S.plan({}), [])
        self.assertEqual(P.get({}, "slow_checks")["run"], [])

    def test_plan_names_tools_and_database(self):
        """Each enabled check names its tool; the database folder is passed on."""
        data = rules(run=["dependencies", "coverage"], osv_database="db")
        self.assertEqual(
            S.plan(data),
            ["check coverage diff-cover", "check dependencies osv-scanner", "db db"],
        )

    def test_regulated_data_gets_no_network(self):
        """Only a project that may send data, and has no database, is given the network."""
        data = rules(run=["dependencies"])
        self.assertIn("network", S.plan(data))
        self.assertNotIn("network", S.plan({**data, "data_class": "regulated"}))
        with self.assertRaises(ValueError):
            S.plan({**data, "data_class": "Regulated"})

    def test_wrong_settings_are_refused(self):
        """An unknown check and an ignored vulnerability without a reason are errors."""
        for data in (rules(run=["lint"]), rules(ignore={"CVE-1": " "}), rules(ignore=["CVE-1"])):
            with self.subTest(data=data), self.assertRaises(ValueError):
                S.plan(data)


class Coverage(Repo):
    """The coverage check."""

    def diff(self, text="diff"):
        """Set the diff of the run.

        Args:
            text: its content.
        """
        os.environ["QS_SLOW_DIFF"] = self.write("changes.diff", text)

    def check(self, report=None, **cfg):
        """Run the check with a stubbed diff-cover.

        Args:
            report: the JSON diff-cover writes.
            **cfg: keys of the section.

        Returns:
            tuple: (status, message, details).
        """

        def tool(cmd, env=None):
            """Write the report where the command asks for it.

            Args:
                cmd: the command.
                env: unused.

            Returns:
                tuple: a successful run.
            """
            del env
            if cmd[0] == "diff-cover":
                out = cmd[cmd.index("--format") + 1].partition(":")[2]
                with open(out, "w", encoding="utf-8") as fh:
                    json.dump(report, fh)
            return 0, "", ""

        with mock.patch.object(S, "run_tool", tool):
            return S.coverage(self.root, settings(**cfg))

    def test_under_the_minimum_warns(self):
        """Less than 80 % of the changed lines is a warning that lists the lines."""
        self.diff()
        self.write("target/site/jacoco/jacoco.xml", "<report/>")
        data = {
            "total_num_lines": 2,
            "total_percent_covered": 50,
            "src_stats": {"A.java": {"violation_lines": [5]}},
        }
        status, message, details = self.check(data)
        self.assertEqual(status, S.WARNING)
        self.assertIn("50 %", message)
        self.assertEqual(details, ["A.java: not covered: 5"])
        data["total_percent_covered"] = 80
        self.assertEqual(self.check(data)[0], S.OK)

    def test_nothing_and_not_checked(self):
        """No base, no change and no report are told apart."""
        self.assertEqual(self.check()[0], S.NOT_CHECKED)
        self.diff("")
        self.assertEqual(self.check()[0], S.NOTHING)
        self.diff()
        self.assertEqual(self.check()[0], S.NOT_CHECKED)
        self.write("out/other.xml", "<report/>")
        self.assertEqual(self.check(coverage_report="missing.xml")[0], S.NOT_CHECKED)
        report = {"total_num_lines": 0}
        self.assertEqual(self.check(report, coverage_report="out/other.xml")[0], S.NOTHING)

    def test_reports_in_usual_places(self):
        """Module reports are found and XML wins over lcov."""
        for rel in (
            "mod/target/site/jacoco/jacoco.xml",
            "coverage/lcov.info",
            "a/b/c/coverage.xml",
        ):
            self.write(rel)
        self.assertEqual(S.find_reports(self.root, ""), ["mod/target/site/jacoco/jacoco.xml"])
        self.write("mod/src/main/java/A.java")
        self.assertEqual(
            S.source_roots(self.root, S.find_reports(self.root, "")), ["mod/src/main/java"]
        )

    def test_host_paths_are_localised(self):
        """A report written on the host names the files of the run."""
        text = "SF:C:\\work\\repo\\a.js <source>C:/work/repo</source>"
        self.assertEqual(
            S.localise(text, "/workspace", "C:/work/repo"),
            "SF:/workspace\\a.js <source>/workspace</source>",
        )


class Dependencies(Repo):
    """The dependencies check, with osv-scanner stubbed."""

    def answer(self, status, report=None, err="", **cfg):
        """Run the check with a stubbed osv-scanner.

        Args:
            status: its exit status.
            report: its JSON report.
            err: its error output.
            **cfg: keys of the section.

        Returns:
            tuple: (status, message, details), with the command in self.cmd.
        """

        def tool(cmd, env=None):
            """Record the call and answer.

            Args:
                cmd: the command.
                env: its variables.

            Returns:
                tuple: the chosen answer.
            """
            self.cmd, self.env = cmd, env
            return status, json.dumps(report or {"results": []}), err

        with mock.patch.object(S, "run_tool", tool):
            return S.dependencies(self.root, settings(**cfg))

    def finding(self):
        """A report with one vulnerability of jinja2.

        Returns:
            dict: the report.
        """
        record = {
            "id": "GHSA-1",
            "affected": [
                {
                    "package": {"name": "Jinja2"},
                    "ranges": [
                        {"type": "ECOSYSTEM", "events": [{"introduced": "0"}, {"fixed": "2.7.2"}]}
                    ],
                }
            ],
        }
        package = {
            "package": {"name": "jinja2", "version": "2.4.1"},
            "groups": [{"ids": ["GHSA-1"], "aliases": ["CVE-2014-1", "GHSA-1"]}],
            "vulnerabilities": [record],
        }
        source = {"path": os.path.join(self.root, "requirements-dev.txt")}
        return {"results": [{"source": source, "packages": [package]}]}

    def test_vulnerability_is_an_error_with_its_fix(self):
        """The finding names the package and the fixed version; an ignored one is listed."""
        self.write("requirements-dev.txt")
        status, _, details = self.answer(1, self.finding())
        self.assertEqual(status, S.ERROR)
        self.assertEqual(
            details, ["requirements-dev.txt: jinja2 2.4.1: GHSA-1 (CVE-2014-1); fixed in 2.7.2"]
        )
        self.assertIn(
            f"requirements.txt:{os.path.join(self.root, 'requirements-dev.txt')}", self.cmd
        )
        status, _, details = self.answer(1, self.finding(), ignore={"CVE-2014-1": "not reached"})
        self.assertEqual(status, S.OK)
        self.assertIn("ignored: not reached", details[0])

    def test_without_network_it_is_not_checked(self):
        """A failure to ask, or a database that did not load, is never ok."""
        self.write("package-lock.json")
        self.assertEqual(
            self.answer(127, err="request failed")[:2], (S.NOT_CHECKED, "request failed")
        )
        self.assertEqual(self.answer(None, err="not installed")[0], S.NOT_CHECKED)
        err = "Error running enricher: no offline version"
        self.assertEqual(self.answer(1, err=err)[0], S.NOT_CHECKED)
        self.assertEqual(self.answer(0, osv_database="gone")[0], S.NOT_CHECKED)

    def test_downloaded_database_runs_offline(self):
        """With a database folder the scanner is told to stay offline."""
        self.write("uv.lock")
        os.environ["QS_SLOW_DB"] = "/db"
        self.assertEqual(self.answer(0, osv_database="db")[0], S.OK)
        self.assertIn("--offline", self.cmd)
        self.assertEqual(self.env, {"OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY": "/db"})

    def test_regulated_without_database_sends_nothing(self):
        """The scanner is not started at all."""
        self.write("uv.lock")
        with mock.patch.object(S, "run_tool") as tool:
            status, message, _ = S.dependencies(self.root, {**settings(), "regulated": True})
        tool.assert_not_called()
        self.assertEqual(status, S.NOT_CHECKED)
        self.assertIn("slow_checks.osv_database", message)

    def test_nothing_to_check(self):
        """No lock file of the project, or none with packages."""
        self.write("node_modules/x/package-lock.json")
        self.write("src/main.py")
        self.assertEqual(self.answer(0)[0], S.NOTHING)
        self.write("go.mod")
        self.assertEqual(self.answer(128)[0], S.NOTHING)


class JavaBugs(Repo):
    """The java_bugs check, with SpotBugs stubbed."""

    XML = (
        "<BugCollection><BugInstance type='NP'><LongMessage>Null</LongMessage>"
        "<SourceLine primary='true' start='5' sourcepath='a/B.java'/></BugInstance></BugCollection>"
    )

    def answer(self, status, xml):
        """Run the check with a stubbed SpotBugs.

        Args:
            status: its exit status.
            xml: the report it writes.

        Returns:
            tuple: (status, message, details).
        """

        def tool(cmd, env=None):
            """Write the report.

            Args:
                cmd: the command.
                env: unused.

            Returns:
                tuple: the chosen answer.
            """
            del env
            with open(cmd[cmd.index("-output") + 1], "w", encoding="utf-8") as fh:
                fh.write(xml)
            return status, "", "boom"

        with mock.patch.object(S, "run_tool", tool):
            return S.java_bugs(self.root, settings())

    def test_finding_names_the_source(self):
        """A bug is an error at its repository path."""
        self.write("src/main/java/a/B.java")
        self.write("target/classes/a/B.class")
        self.assertEqual(
            self.answer(0, self.XML)[::2], (S.ERROR, ["src/main/java/a/B.java:5: NP: Null"])
        )
        self.assertEqual(self.answer(0, "<BugCollection/>")[0], S.OK)
        self.assertEqual(self.answer(1, "")[0], S.NOT_CHECKED)

    def test_without_classes(self):
        """Test classes do not count; without any class it is not checked."""
        self.assertEqual(self.answer(0, self.XML)[0], S.NOTHING)
        self.write("src/main/java/a/B.java")
        self.write("target/test-classes/a/BTest.class")
        self.assertEqual(self.answer(0, self.XML)[0], S.NOT_CHECKED)


if __name__ == "__main__":
    unittest.main()
