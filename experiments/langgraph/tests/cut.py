"""Run the command line and kill the process inside one step, to test how it resumes.

Usage: cut.py <step> <point> <lg arguments>. Point "after" kills when the step has done all its
work but nothing is saved yet; "midway" (step "work") kills with a half written file in the copy.
"""

import os
import signal
import sys

import flow
import lg
import workers


def kill() -> None:
    """End this process at once, without any cleanup."""
    os.kill(os.getpid(), getattr(signal, "SIGKILL", signal.SIGTERM))


def cut_after(name: str) -> None:
    """Make a step kill the process right after it ran.

    :param name: name of the step.
    """
    step = flow.NODES[name]

    def cut(state, store):
        """Run the step and die before its result is saved.

        :param state: state of the task.
        :param store: database of the home folder.
        """
        step(state, store)
        kill()

    flow.NODES[name] = cut


def cut_midway() -> None:
    """Make the simulated worker die after writing part of its work."""

    def cut(prompt, copy, attempt, accept_edits):
        """Leave a partial file and die.

        :param prompt: text of the task, unused.
        :param copy: copy of the repository.
        :param attempt: attempt number, unused.
        :param accept_edits: unused.
        """
        (copy / "partial.txt").write_text("half", encoding="utf-8")
        kill()

    workers.WORKERS["simulated"] = cut


if __name__ == "__main__":
    if sys.argv[2] == "midway":
        cut_midway()
    else:
        cut_after(sys.argv[1])
    lg.main(sys.argv[3:])
