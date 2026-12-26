"""Unit tests for the single log file handle of the engine."""

import builtins
import os
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import qslog  # noqa: E402


def lines(path):
    """Lines of a text file.

    Args:
        path: the file.

    Returns:
        list: the lines without their ends.
    """
    with open(path, encoding="utf-8") as fh:
        return fh.read().splitlines()


class LogHandle(unittest.TestCase):
    """The log is opened once and every line is on disk when log() returns."""

    def setUp(self):
        """Create a log folder and close the handle afterwards."""
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.addCleanup(qslog.close)

    def test_one_open_and_every_line_flushed(self):
        """Lines written through the handle and by another process are all whole."""
        path = os.path.join(self.tmp.name, "sub", "q.log")
        with (
            mock.patch.dict(os.environ, {"QUALITY_LOG_FILE": path}),
            mock.patch.object(builtins, "open", wraps=open) as opened,
        ):
            qslog.log("INFO", "a", "first")
            qslog.log("INFO", "a", "second")
            self.assertEqual(opened.call_count, 1)
        with open(path, "a", encoding="utf-8") as other:
            other.write("outside\n")
        with mock.patch.dict(os.environ, {"QUALITY_LOG_FILE": path}):
            qslog.log("INFO", "a", "third")
        got = lines(path)
        self.assertEqual(
            [g.split("msg=")[-1] for g in got], ['"first"', '"second"', "outside", '"third"']
        )

    def test_new_path_and_unwritable_path(self):
        """A new path gets its own handle; a path that cannot be written is ignored."""
        first, second = (os.path.join(self.tmp.name, n) for n in ("one.log", "two.log"))
        for path in (first, self.tmp.name, second):
            with mock.patch.dict(os.environ, {"QUALITY_LOG_FILE": path}):
                qslog.log("INFO", "a", "x")
        self.assertEqual((len(lines(first)), len(lines(second))), (1, 1))


if __name__ == "__main__":
    unittest.main()
