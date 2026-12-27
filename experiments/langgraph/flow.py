"""The workflow: take a task, work, quality gate, approval of the human, lesson.

A step interrupted by a cut runs again from its beginning, so every step is repeatable: the work
travels in the state as a patch, each step works in a new copy of the repository, files are
replaced atomically and the original repository is only read.
"""

import functools
import operator
import os
import shutil
import sqlite3
import subprocess
import tempfile
from pathlib import Path
from typing import Annotated, TypedDict

from langgraph.checkpoint.sqlite import SqliteSaver
from langgraph.graph import END, START, StateGraph
from langgraph.types import Command, interrupt
from store import Store
from workers import WORKERS

MAX_ATTEMPTS = 3
GATE_TIMEOUT_SECONDS = 1800
GATE_CANNOT_RUN = (125, 126, 127)
OUTPUT_LIMIT = 4000
LOCAL_FILES = (".quality-rules.json", "AGENTS.md", "CLAUDE.md")


class State(TypedDict, total=False):
    """Everything a task needs to go on after a cut."""

    task_id: int
    text: str
    repo: str
    worker: str
    accept_edits: bool
    gate: list[str]
    base: str
    patch: bytes
    files: list[str]
    attempt: int
    feedback: str
    gate_ok: bool
    gate_output: str
    pending: Annotated[list[str], operator.add]
    reasons: Annotated[list[str], operator.add]
    outcome: str


def git(cwd: Path, *args: str, data: bytes | None = None) -> bytes:
    """Run git.

    :param cwd: folder to run it in.
    :param args: arguments of git.
    :param data: bytes for its standard input.
    :returns: its standard output.
    :raises RuntimeError: when git fails, with its message.
    """
    done = subprocess.run(["git", *args], cwd=cwd, input=data, capture_output=True, check=False)
    if done.returncode:
        raise RuntimeError(f"git {args[0]}: {done.stderr.decode(errors='replace').strip()}")
    return done.stdout


def write_atomic(path: Path, data: bytes) -> None:
    """Replace a file in one move, so a cut never leaves half a file.

    :param path: file to write; its folder is created.
    :param data: new content.
    :raises OSError: when the file cannot be written.
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + ".part")
    partial.write_bytes(data)
    os.replace(partial, path)


def fresh_copy(state: State, store: Store) -> Path:
    """Clone the repository at the base commit and apply the work done so far.

    A new folder each time: a process left alive by a cut cannot touch the next execution. The
    copy has no remote, so nothing can be pushed from it.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: the folder of the copy.
    :raises RuntimeError: when git fails.
    """
    parent = store.home / "copies" / str(state["task_id"])
    shutil.rmtree(parent, ignore_errors=True)
    parent.mkdir(parents=True, exist_ok=True)
    copy = Path(tempfile.mkdtemp(dir=parent))
    repo = Path(state["repo"])
    git(parent, "clone", "-q", "--no-checkout", "-c", "core.autocrlf=false", str(repo), str(copy))
    git(copy, "checkout", "-q", "--detach", state["base"])
    git(copy, "remote", "remove", "origin")
    exclude = copy / ".git" / "info" / "exclude"
    exclude.parent.mkdir(exist_ok=True)
    for name in LOCAL_FILES:
        if (repo / name).is_file() and not (copy / name).exists():
            shutil.copyfile(repo / name, copy / name)
            with exclude.open("a", encoding="utf-8") as out:
                out.write(f"\n/{name}\n")
    if state.get("patch"):
        git(copy, "apply", "--index", "--whitespace=nowarn", "-", data=state["patch"])
    return copy


def changes(copy: Path, base: str) -> dict:
    """Read what differs from the base commit.

    :param copy: copy of the repository.
    :param base: base commit.
    :returns: state update with the binary patch and the files that still exist.
    :raises RuntimeError: when git fails.
    """
    git(copy, "add", "-A")
    patch = git(copy, "diff", "--cached", "--binary", "--no-renames", base)
    names = git(copy, "diff", "--cached", "--name-only", "-z", "--diff-filter=ACMR", base)
    return {"patch": patch, "files": [n.decode() for n in names.split(b"\0") if n]}


def build_prompt(state: State) -> str:
    """Write what the worker is asked to do in this attempt.

    :param state: state of the task.
    :returns: the task, the rules of the copy and the findings to fix, if any.
    """
    prompt = (
        f"Task:\n{state['text']}\n\n"
        "Work only in this folder, a disposable copy of the repository. Do not commit or push. "
        "If an action needs a permission, do not look for another way: say what is pending."
    )
    if state.get("feedback"):
        prompt += f"\n\nYour previous work is in place. Fix this:\n{state['feedback']}"
    return prompt


def take(state: State, store: Store) -> dict:
    """Fix the commit the task starts from.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: state update with the base commit.
    :raises RuntimeError: when the folder is not a git repository with commits.
    """
    with store.step(state["task_id"], "take", 0):
        base = git(Path(state["repo"]), "rev-parse", "HEAD").decode().strip()
    return {"base": base, "attempt": 0}


def work(state: State, store: Store) -> dict:
    """Let the worker do one attempt on a new copy.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: state update with the attempt number, the patch and the pending permissions.
    :raises RuntimeError: when the worker fails; the next start repeats this step.
    """
    attempt = state["attempt"] + 1
    with store.step(state["task_id"], "work", attempt) as usage:
        copy = fresh_copy(state, store)
        worker = WORKERS[state["worker"]]
        result = worker(build_prompt(state), copy, attempt, state["accept_edits"])
        usage.update(result.usage)
        if result.error:
            raise RuntimeError(f"worker failed: {result.error}")
        update = changes(copy, state["base"])
    return {**update, "attempt": attempt, "pending": result.pending}


def docker_is_down(command: list[str]) -> bool:
    """Tell whether a failure of the suite gate is only Docker not answering.

    The script of the suite ends with the same code for findings and for a stopped Docker, which
    would spend the attempts on nothing.

    :param command: program and first arguments of the gate.
    :returns: True when the gate is the one of the suite and Docker does not answer.
    """
    docker = shutil.which("docker")
    if not command[-1].endswith("qs-run.sh") or not docker:
        return False
    return subprocess.run([docker, "info"], capture_output=True, check=False).returncode != 0


def run_gate(command: list[str], copy: Path, files: list[str]) -> tuple[bool, str]:
    """Call the quality gate on the changed files.

    :param command: program and first arguments of the gate; the files are appended.
    :param copy: copy of the repository, used as working folder.
    :param files: changed files, relative to the copy.
    :returns: whether it passed and the end of its output.
    :raises RuntimeError: when the gate itself cannot run.
    :raises subprocess.TimeoutExpired: when it takes longer than the limit.
    """
    program = shutil.which(command[0])
    if not program:
        raise RuntimeError(f"gate not found: {command[0]}")
    done = subprocess.run(
        [program, *command[1:], *files],
        cwd=copy,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=GATE_TIMEOUT_SECONDS,
        check=False,
    )
    output = (done.stdout + done.stderr)[-OUTPUT_LIMIT:]
    if done.returncode in GATE_CANNOT_RUN or (done.returncode and docker_is_down(command)):
        raise RuntimeError(f"gate could not run (code {done.returncode}): {output}")
    return done.returncode == 0, output


def gate(state: State, store: Store) -> dict:
    """Judge the patch and leave a preview of it for the human.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: state update with the verdict, the findings and the patch the gate may format.
    :raises RuntimeError: when the gate cannot run.
    """
    with store.step(state["task_id"], "gate", state["attempt"]):
        copy = fresh_copy(state, store)
        update = changes(copy, state["base"])
        if not update["patch"]:
            passed, output = False, "No file was changed."
        elif update["files"]:
            passed, output = run_gate(state["gate"], copy, update["files"])
            update = changes(copy, state["base"])
        else:
            passed, output = True, "Only deletions: nothing to check."
        write_atomic(store.home / "previews" / f"{state['task_id']}.patch", update["patch"])
    feedback = "" if passed else f"The quality gate failed:\n{output}"
    return {**update, "gate_ok": passed, "gate_output": output, "feedback": feedback}


def after_gate(state: State) -> str:
    """Choose the step after the gate.

    :param state: state of the task.
    :returns: "approval" when it passed, "work" while attempts remain, otherwise "give_up".
    """
    if state["gate_ok"]:
        return "approval"
    return "work" if state["attempt"] < MAX_ATTEMPTS else "give_up"


def give_up(state: State, store: Store) -> dict:
    """Close a task whose attempts are spent.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: state update with the outcome.
    """
    with store.step(state["task_id"], "give_up", state["attempt"]):
        pass
    return {"outcome": "gave up: the gate still fails"}


def approval(state: State, store: Store) -> Command:
    """Stop the program until the human answers.

    Nothing comes before the question: the whole step runs again when the answer arrives.

    :param state: state of the task.
    :param store: database of the home folder, unused.
    :returns: where to go: "deliver" on approve, "work" on reject, "lesson" on stop.
    """
    answer = interrupt({"task": state["task_id"], "files": state["files"]})
    if answer["decision"] == "approve":
        return Command(goto="deliver")
    if answer["decision"] == "reject":
        reason = answer["reason"]
        update = {"attempt": 0, "reasons": [reason], "feedback": f"The human rejected it: {reason}"}
        return Command(goto="work", update=update)
    return Command(goto="lesson", update={"outcome": "stopped by the human"})


def deliver(state: State, store: Store) -> dict:
    """Publish the approved patch as a file; applying it stays with the human.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: state update with the outcome.
    :raises OSError: when the file cannot be written.
    """
    with store.step(state["task_id"], "deliver", state["attempt"]):
        target = store.home / "results" / f"{state['task_id']}.patch"
        write_atomic(target, state["patch"])
    return {"outcome": "approved"}


def lesson(state: State, store: Store) -> dict:
    """Write what happened, for the next task.

    :param state: state of the task.
    :param store: database of the home folder.
    :returns: an empty state update.
    :raises OSError: when the file cannot be written.
    """
    with store.step(state["task_id"], "lesson", state["attempt"]):
        lines = [f"# Task {state['task_id']}: {state['outcome']}", "", state["text"], ""]
        lines += [f"- Rejected: {reason}" for reason in state.get("reasons", [])]
        lines += [f"- Pending permission: {item}" for item in state.get("pending", [])]
        lines += ["", "Last gate output:", "", state.get("gate_output", "").strip(), ""]
        path = store.home / "lessons" / f"{state['task_id']}.md"
        write_atomic(path, "\n".join(lines).encode())
    return {}


NODES = {
    "take": take,
    "work": work,
    "gate": gate,
    "give_up": give_up,
    "approval": approval,
    "deliver": deliver,
    "lesson": lesson,
}


def build(store: Store):
    """Assemble the graph, saving its state in the database of the store.

    :param store: database of the home folder.
    :returns: the compiled graph.
    """
    graph = StateGraph(State)
    for name, node in NODES.items():
        targets = ("deliver", "work", "lesson") if name == "approval" else None
        graph.add_node(name, functools.partial(node, store=store), destinations=targets)
    graph.add_edge(START, "take")
    graph.add_edge("take", "work")
    graph.add_edge("work", "gate")
    graph.add_conditional_edges("gate", after_gate, ["approval", "work", "give_up"])
    graph.add_edge("give_up", "lesson")
    graph.add_edge("deliver", "lesson")
    graph.add_edge("lesson", END)
    connection = sqlite3.connect(store.path, check_same_thread=False, timeout=30)
    return graph.compile(checkpointer=SqliteSaver(connection))
