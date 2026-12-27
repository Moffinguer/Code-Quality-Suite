"""Unit tests for attributing tool findings to files by their repository path."""

import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import runner  # noqa: E402


def failed(files, out):
    """Files marked ERROR by a failed run.

    Args:
        files: the files of the run.
        out: the tool output.

    Returns:
        list: the files with status ERROR.
    """
    res = runner.StepResult("fake", "lint")
    runner._attribute(res, files, False, out)
    return [f for f in files if res.status[f] == "ERROR"]


class AttributePaths(unittest.TestCase):
    """A finding marks the file of its path, not every file with that name."""

    def test_same_name_in_two_folders(self):
        """Relative, absolute container and Windows paths mark one file."""
        files = ["a/x.py", "b/x.py"]
        for path in ("a/x.py", "./a/x.py", "/workspace/a/x.py", "a\\x.py", "C:\\repo\\a\\x.py"):
            with self.subTest(path=path):
                self.assertEqual(failed(files, f"{path}:1:1: error"), ["a/x.py"])

    def test_root_file_and_nested_file_of_the_same_name(self):
        """The path of the nested file is not the root one, and the other way round."""
        files = ["x.py", "a/x.py"]
        self.assertEqual(failed(files, "/workspace/a/x.py:1: error"), ["a/x.py"])
        self.assertEqual(failed(files, "/workspace/x.py:1: error"), ["x.py"])

    def test_file_name_alone_marks_every_file_with_it(self):
        """Without any path of the run, the file name decides."""
        files = ["a/x.py", "b/x.py", "a/y.py"]
        self.assertEqual(failed(files, "x.py:1: error"), ["a/x.py", "b/x.py"])

    def test_longer_names_and_silent_failures(self):
        """A longer name is not a match; output that names nothing marks all."""
        files = ["ot.sh", "publish_ot.sh"]
        self.assertEqual(failed(files, "publish_ot.sh:1: error"), ["publish_ot.sh"])
        self.assertEqual(failed(files, "timeout after 300s"), files)


if __name__ == "__main__":
    unittest.main()
