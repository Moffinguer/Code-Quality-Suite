"""Tests of the workflow with the simulated worker; no model is called."""

import json
import os
import shlex
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import flow
import workers
from store import Store, single_runner

HERE = Path(__file__).resolve().parent
FOLDER = HERE.parent
GATE = shlex.join([Path(sys.executable).as_posix(), (HERE / "fake_gate.py").as_posix()])


class Workflow(unittest.TestCase):
    """Each test gets a new repository and home folder."""

    def setUp(self) -> None:
        """Create a repository with one commit."""
        root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, root, ignore_errors=True)
        self.home, self.repo = root / "home", root / "repo"
        self.repo.mkdir()
        self.git("init", "-q")
        (self.repo / "readme.txt").write_text("one\n", encoding="utf-8")
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qm", "one")

    def git(self, *args: str) -> str:
        """Run git in the repository.

        :param args: arguments of git.
        :returns: its output.
        :raises subprocess.CalledProcessError: when git fails.
        """
        return subprocess.run(
            ["git", *args], cwd=self.repo, check=True, capture_output=True, text=True
        ).stdout

    def lg(self, *args: str, cut: tuple[str, str] | None = None) -> subprocess.CompletedProcess:
        """Run the command line in its own process.

        :param args: command and arguments.
        :param cut: step and point where the process must be killed.
        :returns: the finished process, with its output.
        """
        program = [str(HERE / "cut.py"), *cut] if cut else [str(FOLDER / "lg.py")]
        return subprocess.run(
            [sys.executable, *program, "--home", str(self.home), *args],
            capture_output=True,
            text=True,
            env={**os.environ, "PYTHONPATH": str(FOLDER)},
            check=False,
        )

    def start(self, *texts: str, **kwargs) -> subprocess.CompletedProcess:
        """Run `start` with the simulated worker and the test gate.

        :param texts: tasks to queue.
        :param kwargs: passed to `lg`.
        :returns: the finished process.
        """
        options = ["--repo", str(self.repo), "--worker", "simulated", "--gate", GATE]
        return self.lg("start", *options, *texts, **kwargs)

    def check(self, done: subprocess.CompletedProcess, expected: str) -> None:
        """Assert that a command ended well and printed a text.

        :param done: finished process.
        :param expected: text its output must hold.
        """
        self.assertEqual(0, done.returncode, done.stderr)
        self.assertIn(expected, done.stdout)

    def result(self) -> str:
        """Read the approved patch of the first task.

        :returns: its text.
        """
        return (self.home / "results" / "1.patch").read_text(encoding="utf-8")

    def executed(self) -> list[tuple[str, str]]:
        """List the step executions of the first task.

        :returns: pairs of step name and result.
        """
        return [(row["step"], row["result"]) for row in Store(self.home).steps(1)]

    def test_approve(self) -> None:
        """A task runs to the approval, waits stopped and delivers a patch that applies."""
        self.check(self.start("add a file"), "waiting for your answer")
        self.assertFalse((self.home / "results").exists())
        self.check(self.start(), "nothing to run")
        self.check(self.lg("answer", "1", "approve"), "done: approved")
        self.assertEqual("", self.git("status", "--porcelain"))
        self.git("apply", str(self.home / "results" / "1.patch"))
        self.assertEqual("attempt 1\n", (self.repo / "lg-simulated.txt").read_text("utf-8"))
        self.assertIn("approved", (self.home / "lessons" / "1.md").read_text("utf-8"))

    def test_attempts(self) -> None:
        """A failing gate is retried with its findings, and passes at the third attempt."""
        self.check(self.start("fix fail:2"), "waiting for your answer")
        self.assertEqual(3, self.executed().count(("work", "ok")))
        self.check(self.lg("status", "1"), "attempt 3, gate passed")

    def test_give_up(self) -> None:
        """After three failures the task ends without asking and delivers nothing."""
        self.check(self.start("fix fail:3"), "done: gave up")
        self.assertEqual(3, self.executed().count(("work", "ok")))
        self.assertFalse((self.home / "results").exists())

    def test_nothing_changed(self) -> None:
        """A worker that changes no file fails the gate."""
        self.check(self.start("idle"), "done: gave up")

    def test_reject_and_stop(self) -> None:
        """A rejection goes back to work with the reason; stop ends the task."""
        self.start("add a file")
        self.assertNotEqual(0, self.lg("answer", "1", "reject").returncode)
        self.check(self.lg("answer", "1", "reject", "too", "short"), "waiting for your answer")
        self.check(self.lg("answer", "1", "stop"), "done: stopped by the human")
        self.assertIn("too short", (self.home / "lessons" / "1.md").read_text("utf-8"))
        self.assertNotEqual(0, self.lg("answer", "1", "approve").returncode)

    def test_queue(self) -> None:
        """Tasks are taken one per start, oldest first."""
        self.check(self.start("first", "second"), "task 1: waiting")
        self.check(self.lg("status"), "2 [queued] second")
        self.check(self.start(), "task 2: waiting")

    def test_pending_permission_and_cost(self) -> None:
        """What needed a permission is listed, and each step has its time and tokens."""
        self.start("deny")
        done = self.lg("status", "1")
        self.check(done, "pending permission: Bash: rm -rf build")
        rows = {row["step"]: row for row in Store(self.home).steps(1)}
        self.assertEqual(10, rows["work"]["output_tokens"])
        self.assertIsNotNone(rows["gate"]["seconds"])

    def cut_then_resume(self, step: str, point: str = "after") -> None:
        """Kill the process inside a step of `start` and check that the next one repeats it.

        :param step: step to cut.
        :param point: "after" or "midway".
        """
        self.assertNotEqual(0, self.start("add a file", cut=(step, point)).returncode)
        self.check(self.lg("status"), f"cut at {step}")
        self.check(self.start(), "waiting for your answer")
        self.assertIn((step, "cut" if point == "midway" else "ok"), self.executed())
        self.check(self.lg("answer", "1", "approve"), "done: approved")
        self.assertIn("+attempt 1\n", self.result())
        self.assertNotIn("attempt 2", self.result())
        self.assertNotIn("partial", self.result())

    def test_cut_take(self) -> None:
        """A cut while taking the task."""
        self.cut_then_resume("take")

    def test_cut_work(self) -> None:
        """A cut after the worker finished does not add its work twice."""
        self.cut_then_resume("work")

    def test_cut_work_midway(self) -> None:
        """A cut in the middle of the work leaves no trace of the partial files."""
        self.cut_then_resume("work", "midway")

    def test_cut_gate(self) -> None:
        """A cut after the gate."""
        self.cut_then_resume("gate")

    def test_cut_later_steps(self) -> None:
        """Cuts while answering, delivering and writing the lesson go on in that step."""
        self.start("add a file")
        self.lg("answer", "1", "approve", cut=("approval", "after"))
        self.lg("answer", "1", "approve", cut=("deliver", "after"))
        self.check(self.lg("status"), "cut at deliver")
        self.start(cut=("lesson", "after"))
        self.check(self.lg("status"), "cut at lesson")
        self.check(self.start(), "done: approved")
        self.assertEqual(1, self.executed().count(("work", "ok")))
        self.assertIn("+attempt 1\n", self.result())

    def test_cut_give_up(self) -> None:
        """A cut while giving up."""
        self.start("fail:3", cut=("give_up", "after"))
        self.check(self.start(), "done: gave up")

    def test_single_runner(self) -> None:
        """A second process cannot move the tasks while one does."""
        with single_runner(self.home):
            done = self.start("x")
        self.assertIn("is running", done.stderr)

    def test_gate_cannot_run(self) -> None:
        """A missing gate stops the program and the next start repeats the step."""
        options = ["--repo", str(self.repo), "--worker", "simulated", "--gate", "no-such-gate"]
        done = self.lg("start", *options, "add")
        self.assertIn("gate not found", done.stderr)
        self.check(self.lg("status"), "cut at gate")


REPLY = {
    "is_error": False,
    "total_cost_usd": 0.5,
    "usage": {"input_tokens": 1, "output_tokens": 2, "cache_read_input_tokens": 3},
    "permission_denials": [{"tool_name": "Bash", "tool_input": {"command": "make"}}],
}


class Claude(unittest.TestCase):
    """The real worker, with the command replaced."""

    def run_worker(self, stdout: str, accept_edits: bool) -> tuple[workers.Result, list[str]]:
        """Call the worker with a command that only returns a text.

        :param stdout: output of the fake command.
        :param accept_edits: option of the worker.
        :returns: the result and the arguments the command got.
        """
        done = subprocess.CompletedProcess([], 0, stdout, "")
        with (
            mock.patch.object(workers.shutil, "which", return_value="claude"),
            mock.patch.object(workers.subprocess, "run", return_value=done) as run,
        ):
            result = workers.claude("task", Path("."), 1, accept_edits)
        return result, run.call_args.args[0]

    def test_counts_and_denials(self) -> None:
        """Tokens are read, denials become pending and no permission is skipped."""
        for accept_edits, mode in ((False, "default"), (True, "acceptEdits")):
            result, argv = self.run_worker(json.dumps(REPLY), accept_edits)
            self.assertEqual(mode, argv[argv.index("--permission-mode") + 1])
            self.assertFalse([a for a in argv if "skip" in a or "bypass" in a])
        self.assertEqual(3, result.usage["cache_read"])
        self.assertEqual(['Bash: {"command": "make"}'], result.pending)
        self.assertEqual("", result.error)

    def test_bad_output(self) -> None:
        """Output that is not JSON is an error."""
        result, _ = self.run_worker("boom", False)
        self.assertEqual("boom", result.error)


class Gate(unittest.TestCase):
    """The call to the quality gate."""

    def test_docker_down(self) -> None:
        """With Docker stopped the suite gate is not a failed attempt."""
        done = subprocess.CompletedProcess([], 1, "", "")
        with (
            mock.patch.object(flow.shutil, "which", side_effect=str),
            mock.patch.object(flow.subprocess, "run", return_value=done),
        ):
            with self.assertRaises(RuntimeError):
                flow.run_gate(["bash", "scripts/qs-run.sh"], Path("."), ["a.py"])
            self.assertFalse(flow.run_gate(["lint"], Path("."), ["a.py"])[0])


class Lock(unittest.TestCase):
    """The lock does not survive its holder."""

    def test_released(self) -> None:
        """A released lock can be taken again."""
        with tempfile.TemporaryDirectory() as folder:
            with single_runner(Path(folder)):
                pass
            with single_runner(Path(folder)):
                self.assertTrue(sqlite3.sqlite_version)


if __name__ == "__main__":
    unittest.main()
