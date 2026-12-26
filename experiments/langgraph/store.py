"""Queue of tasks, log of step costs and the single-runner lock, all in SQLite."""

import contextlib
import json
import sqlite3
import time
from collections.abc import Iterator
from pathlib import Path

COUNTERS = ("input_tokens", "output_tokens", "cache_read", "cache_write", "cost")

SCHEMA = """
CREATE TABLE IF NOT EXISTS tasks(id INTEGER PRIMARY KEY, settings TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS steps(
    id INTEGER PRIMARY KEY, task INTEGER NOT NULL, step TEXT NOT NULL, attempt INTEGER NOT NULL,
    result TEXT NOT NULL DEFAULT 'cut', seconds REAL,
    input_tokens INTEGER, output_tokens INTEGER, cache_read INTEGER, cache_write INTEGER,
    cost REAL);
"""


class Store:
    """The state database of one home folder."""

    def __init__(self, home: Path):
        """Open or create the database.

        :param home: folder that holds every file of the workflow.
        :raises sqlite3.Error: when the database cannot be opened.
        """
        home.mkdir(parents=True, exist_ok=True)
        self.home = home
        self.path = home / "state.sqlite"
        self.db = sqlite3.connect(self.path, isolation_level=None, timeout=30)
        self.db.executescript(SCHEMA)

    def add(self, settings: dict) -> int:
        """Queue a task.

        :param settings: the initial state of the task, without its identifier.
        :returns: the identifier of the task.
        """
        cursor = self.db.execute("INSERT INTO tasks(settings) VALUES(?)", (json.dumps(settings),))
        return int(cursor.lastrowid or 0)

    def tasks(self) -> list[tuple[int, dict]]:
        """List the tasks in the order they were queued.

        :returns: pairs of identifier and settings.
        """
        rows = self.db.execute("SELECT id, settings FROM tasks ORDER BY id")
        return [(row[0], json.loads(row[1])) for row in rows]

    @contextlib.contextmanager
    def step(self, task: int, name: str, attempt: int) -> Iterator[dict]:
        """Record the time and tokens of one execution of a step.

        The row is written before the step runs, so an execution that was killed stays visible
        as "cut". The block fills the yielded dictionary with the counters it knows.

        :param task: identifier of the task.
        :param name: name of the step.
        :param attempt: attempt number the step belongs to.
        :returns: context manager yielding the counters to store.
        :raises Exception: whatever the block raises, after recording the step as "failed".
        """
        row = self.db.execute(
            "INSERT INTO steps(task, step, attempt) VALUES(?, ?, ?)", (task, name, attempt)
        ).lastrowid
        usage: dict = {}
        result = "failed"
        start = time.monotonic()
        try:
            yield usage
            result = "ok"
        finally:
            assignments = ", ".join(f"{column} = ?" for column in COUNTERS)
            values = [usage.get(column) for column in COUNTERS]
            self.db.execute(
                f"UPDATE steps SET result = ?, seconds = ?, {assignments} WHERE id = ?",
                (result, time.monotonic() - start, *values, row),
            )

    def steps(self, task: int) -> list[dict]:
        """List the recorded step executions of a task.

        :param task: identifier of the task.
        :returns: one dictionary per execution, oldest first.
        """
        columns = ("step", "attempt", "result", "seconds", *COUNTERS)
        rows = self.db.execute(
            f"SELECT {', '.join(columns)} FROM steps WHERE task = ? ORDER BY id", (task,)
        )
        return [dict(zip(columns, row, strict=True)) for row in rows]


@contextlib.contextmanager
def single_runner(home: Path) -> Iterator[None]:
    """Let only one process at a time move the workflow of a home folder.

    The lock is an exclusive SQLite transaction, which the system releases when the process dies.

    :param home: folder that holds every file of the workflow.
    :returns: context manager that holds the lock.
    :raises SystemExit: when another process holds it.
    """
    home.mkdir(parents=True, exist_ok=True)
    lock = sqlite3.connect(home / "lock.sqlite", isolation_level=None, timeout=0)
    try:
        try:
            lock.execute("BEGIN EXCLUSIVE")
        except sqlite3.OperationalError as error:
            raise SystemExit(f"another start or answer is running on {home}") from error
        yield
    finally:
        lock.close()
