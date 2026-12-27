"""Unit tests for experiments/tokeneconomizer/session_tokens.py, with made-up records only."""

import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path

PROGRAM = (
    Path(__file__).resolve().parents[2] / "experiments" / "tokeneconomizer" / "session_tokens.py"
)
SPEC = importlib.util.spec_from_file_location("session_tokens", PROGRAM)
assert SPEC is not None
assert SPEC.loader is not None
session_tokens = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(session_tokens)

INSTALL = "2026-06-01T00:00:00Z"
SECRET = "do-not-print-me"


def record(message_id, day, tokens=10, month=5):
    """Return one made-up assistant record with `tokens` in each of the four usage fields."""
    return {
        "type": "assistant",
        "timestamp": f"2026-{month:02d}-{day:02d}T10:00:00.000Z",
        "cwd": SECRET,
        "message": {
            "id": message_id,
            "model": SECRET,
            "content": [{"type": "text", "text": SECRET}],
            "usage": dict.fromkeys(session_tokens.FIELDS, tokens),
        },
    }


class SessionTokensTest(unittest.TestCase):
    """The program against a temporary records folder."""

    def setUp(self):
        """Create the records folder."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.records = Path(folder.name)

    def write(self, name, *entries):
        """Write a record file; a text entry is written as it is."""
        path = self.records / name
        path.parent.mkdir(parents=True, exist_ok=True)
        lines = [entry if isinstance(entry, str) else json.dumps(entry) for entry in entries]
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    def run_program(self):
        """Run the program. Returns (exit code, standard output)."""
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            code = session_tokens.main([str(self.records), "--installed-at", INSTALL])
        return code, output.getvalue()

    def write_sides(self, count):
        """Write `count` sessions before the install (100 tokens) and as many after (50)."""
        for number in range(1, count + 1):
            self.write(f"{SECRET}-b{number}.jsonl", record(f"b{number}", number, 100))
            self.write(f"{SECRET}-a{number}.jsonl", record(f"a{number}", number, 50, month=7))

    def test_compares_ten_sessions_on_each_side(self):
        """Ten sessions a side give the means, the medians and the change."""
        self.write_sides(10)
        code, output = self.run_program()
        self.assertEqual(code, 0)
        self.assertIn("mean before 100 100 100 100 400", output)
        self.assertIn("median after 50 50 50 50 200", output)
        self.assertIn("mean change -50.0% -50.0% -50.0% -50.0% -50.0%", output)

    def test_prints_no_text_of_the_sessions(self):
        """Content, folders, model names and file names never reach the output."""
        self.write_sides(10)
        self.assertNotIn(SECRET, self.run_program()[1])

    def test_nine_sessions_are_not_compared(self):
        """Fewer than ten sessions a side give the rows but no comparison."""
        self.write_sides(9)
        code, output = self.run_program()
        self.assertEqual(code, 2)
        self.assertIn("not compared", output)
        self.assertNotIn("mean", output)

    def test_repeated_blocks_subagents_and_resumed_history(self):
        """Each message counts once, a subagent counts in its session."""
        self.write("one.jsonl", record("m1", 1, 1), record("m1", 1, 5))
        self.write("one/subagents/agent-x.jsonl", record("m2", 1, 2))
        self.write("two.jsonl", record("m1", 1, 5), record("m3", 2, 7))
        output = self.run_program()[1]
        self.assertIn("before 1 7 7 7 7 28", output)
        self.assertIn("before 2 7 7 7 7 28", output)

    def test_a_session_across_the_install_is_left_out(self):
        """A session with records on both sides belongs to neither."""
        self.write("one.jsonl", record("m1", 30), record("m2", 2, month=6))
        self.assertIn("across the install: 1", self.run_program()[1])

    def test_unknown_format_is_said(self):
        """Records of another shape are reported, never counted as zero."""
        other = record("m1", 1)
        other["message"]["usage"] = {"prompt": 3}
        self.write("one.jsonl", other)
        self.write("two.jsonl", "not json " + SECRET)
        code, output = self.run_program()
        self.assertEqual(code, 2)
        self.assertIn("the record format is unknown", output)
        self.assertIn("unknown format: 2", output)
        self.assertNotIn(SECRET, output)

    def test_missing_folder(self):
        """A folder that does not exist gives exit code 2."""
        with contextlib.redirect_stderr(io.StringIO()):
            code = session_tokens.main([str(self.records / "none"), "--installed-at", INSTALL])
        self.assertEqual(code, 2)


if __name__ == "__main__":
    unittest.main()
