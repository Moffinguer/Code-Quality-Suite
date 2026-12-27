#!/usr/bin/env python3
"""Command line of the trial workflow: start, status and answer."""

import argparse
import os
import shlex
import sys
from pathlib import Path

# why: with a LangSmith variable in the shell the library would send prompts to that service
os.environ["LANGSMITH_TRACING"] = os.environ["LANGCHAIN_TRACING_V2"] = "false"

from flow import build
from langgraph.types import Command
from store import COUNTERS, Store, single_runner
from workers import WORKERS

SUITE = Path(__file__).resolve().parents[2]


def config(task_id: int) -> dict:
    """Name the saved thread of a task.

    :param task_id: identifier of the task.
    :returns: the run configuration of the graph.
    """
    return {"configurable": {"thread_id": str(task_id)}, "recursion_limit": 1000}


def describe(snapshot) -> str:
    """Say where a task stands.

    :param snapshot: saved state of its thread.
    :returns: "queued", "waiting for your answer", "cut at <step>" or "done: <outcome>".
    """
    if any(task.interrupts for task in snapshot.tasks):
        return "waiting for your answer"
    if snapshot.next:
        return f"cut at {snapshot.next[0]}"
    if not snapshot.values:
        return "queued"
    return f"done: {snapshot.values.get('outcome')}"


def advance(graph, task_id: int, value) -> None:
    """Run a task until it stops, saving each step before the next one begins.

    :param graph: compiled graph.
    :param task_id: identifier of the task.
    :param value: initial state, an answer, or None to go on where it was cut.
    :raises SystemExit: when a step fails; the state stays before that step.
    """
    try:
        graph.invoke(value, config(task_id), durability="sync")
    except Exception as error:
        raise SystemExit(f"task {task_id} stopped: {error}\nrun `start` again to retry") from error
    print(f"task {task_id}: {describe(graph.get_state(config(task_id)))}")


def enqueue(store: Store, args: argparse.Namespace) -> None:
    """Queue the tasks given on the command line.

    :param store: database of the home folder.
    :param args: parsed arguments of `start`.
    :raises OSError: when the task file cannot be read.
    """
    texts = list(args.task)
    if args.file:
        texts.append(Path(args.file).read_text(encoding="utf-8"))
    gate = (
        shlex.split(args.gate) if args.gate else ["bash", (SUITE / "scripts/qs-run.sh").as_posix()]
    )
    for text in texts:
        task_id = store.add(
            {
                "text": text,
                "repo": Path(args.repo).resolve().as_posix(),
                "worker": args.worker,
                "accept_edits": args.accept_edits,
                "gate": gate,
            }
        )
        print(f"task {task_id}: queued")


def start(store: Store, args: argparse.Namespace) -> None:
    """Queue the given tasks, then go on with a cut task or take the oldest queued one.

    :param store: database of the home folder.
    :param args: parsed arguments of `start`.
    :raises SystemExit: when a step fails.
    """
    enqueue(store, args)
    graph = build(store)
    queued = None
    for task_id, settings in store.tasks():
        state = describe(graph.get_state(config(task_id)))
        if state.startswith("cut"):
            print(f"task {task_id}: resuming, {state}")
            advance(graph, task_id, None)
            return
        if state == "queued" and not queued:
            queued = (task_id, {**settings, "task_id": task_id})
    if queued:
        advance(graph, *queued)
    else:
        print("nothing to run; see `status`")


def report(store: Store, graph, task_id: int) -> None:
    """Print the detail of one task: result, pending permissions and cost of each step.

    :param store: database of the home folder.
    :param graph: compiled graph.
    :param task_id: identifier of the task.
    """
    snapshot = graph.get_state(config(task_id))
    values = snapshot.values
    print(f"task {task_id}: {describe(snapshot)}")
    if values.get("gate_output") is not None:
        print(f"attempt {values['attempt']}, gate {'passed' if values['gate_ok'] else 'failed'}")
        print(f"files: {', '.join(values['files']) or '-'}")
        print(f"patch: {store.home / 'previews' / f'{task_id}.patch'}")
    for item in values.get("pending", []):
        print(f"pending permission: {item}")
    if not values.get("gate_ok", True):
        print(values["gate_output"].strip())
    print("step attempt result seconds " + " ".join(COUNTERS))
    for row in store.steps(task_id):
        seconds = "-" if row["seconds"] is None else f"{row['seconds']:.1f}"
        counters = " ".join("-" if row[c] is None else str(row[c]) for c in COUNTERS)
        print(f"{row['step']} {row['attempt']} {row['result']} {seconds} {counters}")


def status(store: Store, args: argparse.Namespace) -> None:
    """Print every task, or the detail of one.

    :param store: database of the home folder.
    :param args: parsed arguments of `status`.
    :raises SystemExit: when the task does not exist.
    """
    graph = build(store)
    tasks = store.tasks()
    if args.task_id is None:
        for task_id, settings in tasks:
            title = (settings["text"].strip().splitlines() or [""])[0][:60]
            print(f"{task_id} [{describe(graph.get_state(config(task_id)))}] {title}")
        return
    if args.task_id not in dict(tasks):
        raise SystemExit(f"no task {args.task_id}")
    report(store, graph, args.task_id)


def answer(store: Store, args: argparse.Namespace) -> None:
    """Give the decision of the human to a waiting task and let it go on.

    :param store: database of the home folder.
    :param args: parsed arguments of `answer`.
    :raises SystemExit: when the task is not waiting, a rejection has no reason or a step fails.
    """
    reason = " ".join(args.reason).strip()
    if args.decision == "reject" and not reason:
        raise SystemExit("reject needs a reason")
    graph = build(store)
    if describe(graph.get_state(config(args.task_id))) != "waiting for your answer":
        raise SystemExit(f"task {args.task_id} is not waiting for an answer")
    advance(graph, args.task_id, Command(resume={"decision": args.decision, "reason": reason}))
    if args.decision == "approve":
        print(f"apply it with: git apply {store.home / 'results' / f'{args.task_id}.patch'}")


def parse(argv: list[str]) -> argparse.Namespace:
    """Read the command line.

    :param argv: arguments without the program name.
    :returns: the parsed arguments.
    :raises SystemExit: on a usage error.
    """
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--home",
        default=os.environ.get("LG_HOME", str(Path.home() / ".qs-langgraph")),
        help="folder of the state, copies and results (default: LG_HOME or ~/.qs-langgraph)",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("start", help="queue tasks and run the next one")
    one.add_argument("task", nargs="*", help="text of a task to queue")
    one.add_argument("--file", help="file whose content is one task")
    one.add_argument("--repo", default=".", help="repository the task works on")
    one.add_argument("--worker", choices=sorted(WORKERS), default="claude")
    one.add_argument("--gate", help="gate command; the changed files are appended")
    one.add_argument(
        "--accept-edits", action="store_true", help="let the agent edit the files of its copy"
    )
    one.set_defaults(run=start)
    one = commands.add_parser("status", help="list the tasks or show one")
    one.add_argument("task_id", nargs="?", type=int)
    one.set_defaults(run=status)
    one = commands.add_parser("answer", help="answer a task that waits")
    one.add_argument("task_id", type=int)
    one.add_argument("decision", choices=["approve", "reject", "stop"])
    one.add_argument("reason", nargs="*")
    one.set_defaults(run=answer)
    return parser.parse_args(argv)


def main(argv: list[str]) -> None:
    """Run one command.

    :param argv: arguments without the program name.
    :raises SystemExit: on a usage error, a busy home folder or a failed step.
    """
    args = parse(argv)
    home = Path(args.home).resolve()
    if args.run is status:
        status(Store(home), args)
        return
    with single_runner(home):
        args.run(Store(home), args)


if __name__ == "__main__":
    main(sys.argv[1:])
