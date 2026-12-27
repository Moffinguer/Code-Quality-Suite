"""Unit tests of tools/skill-check.py with a fake claude and a fake gateway.

No request reaches a real model: the fake claude is a small Python program and the fake gateway
a local HTTP server.

python3 -m unittest tests.unit.test_skill_check -v
"""

import contextlib
import http.server
import importlib.util
import io
import json
import os
import sys
import tempfile
import threading
import unittest
from typing import ClassVar
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = importlib.util.spec_from_file_location(
    "skill_check", os.path.join(ROOT, "tools", "skill-check.py")
)
assert SPEC is not None
assert SPEC.loader is not None
skill_check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(skill_check)

# why: one token per character makes the expected difference exact; FAKE_MODE breaks it on purpose
FAKE_CLAUDE = """
import json, os, sys
prompt = sys.stdin.buffer.read().decode("utf-8")
mode = os.environ.get("FAKE_MODE", "")
entry = {"args": sys.argv[1:], "cwd": os.getcwd(), "files": os.listdir("."), "prompt": prompt}
with open(os.environ["FAKE_LOG"], "a", encoding="utf-8") as log:
    log.write(json.dumps(entry) + chr(10))
if mode == "login":
    print(json.dumps({"is_error": True, "result": "Please run /login"}))
    sys.exit(1)
usage = {"input_tokens": 2, "cache_read_input_tokens": 5}
usage["cache_creation_input_tokens"] = len(prompt)
reply = "yes" if "<instructions>" in prompt else "no"
print(json.dumps({"is_error": False, "result": reply, "usage": usage}))
"""

CASES = {
    "skill": "demo",
    "cases": [{"id": "says-yes", "request": "Answer.", "checks": [{"present": "yes"}]}],
}


class Gateway(http.server.BaseHTTPRequestHandler):
    """A fake OpenAI endpoint that always replies "yes" and keeps what it receives."""

    received: ClassVar[list] = []

    def do_POST(self):
        """Answer one chat completion. Parameters: none. Returns: None."""
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.received.append((self.path, self.headers.get("Authorization"), body))
        answer = json.dumps({"choices": [{"message": {"content": "yes"}}]}).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Length", str(len(answer)))
        self.end_headers()
        self.wfile.write(answer)

    def log_message(self, *args):
        """Keep the server quiet. Parameters: those of the base class. Returns: None."""


class SkillCheckTest(unittest.TestCase):
    """Each test works in its own temporary folder with its own fake claude."""

    def setUp(self):
        """Write the fake claude, a skill and its cases. Parameters: none. Returns: None."""
        folder = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(folder.cleanup)
        self.folder = folder.name
        self.log = os.path.join(self.folder, "calls.log")
        self.claude = [sys.executable, self.write("claude.py", FAKE_CLAUDE)]
        self.write("demo.json", json.dumps(CASES))
        self.skill = self.write("SKILL.md", "Say yes.\n")
        self.patch(mock.patch.object(skill_check, "CASES_DIR", self.folder))
        self.patch(mock.patch.dict(os.environ, {"FAKE_LOG": self.log, "CI": ""}))
        os.environ.pop("QS_CLAUDE", None)
        os.environ.pop("QS_GATEWAY_KEY", None)
        os.environ["QS_GATEWAY_URL"] = "http://127.0.0.1:9"

    def patch(self, patcher):
        """Apply a patch until the test ends. Parameters: patcher. Returns: None."""
        patcher.start()
        self.addCleanup(patcher.stop)

    def write(self, name, text):
        """Write a file of the test. Parameters: name, text. Returns: its path."""
        path = os.path.join(self.folder, name)
        with open(path, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        return path

    def calls(self):
        """The requests that the fake claude got. Parameters: none. Returns: a list."""
        if not os.path.exists(self.log):
            return []
        with open(self.log, encoding="utf-8") as handle:
            return [json.loads(line) for line in handle]

    def gateway(self):
        """Start the fake gateway. Parameters: none. Returns: the list of what it receives."""
        Gateway.received = []
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Gateway)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        os.environ["QS_GATEWAY_URL"] = f"http://127.0.0.1:{server.server_port}"
        os.environ["QS_GATEWAY_KEY"] = "test-key"
        return Gateway.received

    def run_tool(self, *argv, claude=None):
        """Run the tool. Parameters: argv; claude, the program. Returns: (code, output)."""
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            code = skill_check.main(list(argv), self.claude if claude is None else claude)
        return code, output.getvalue()

    def test_tokens_is_the_difference_of_two_requests(self):
        """K1: with minus without the text, cached tokens included."""
        added = "\n\nSay yes.\n"
        code, output = self.run_tool("tokens", self.skill)
        self.assertEqual(code, 0, output)
        self.assertIn("this run makes 2 requests", output)
        self.assertIn(f"SKILL.md: {len(added)} tokens", output)
        first, second = self.calls()
        self.assertEqual(second["prompt"], first["prompt"] + added)

    def test_claude_runs_in_an_empty_folder_without_tools(self):
        """K1: nothing but the text is sent, no tool is on and no permission is skipped."""
        self.run_tool("tokens", self.skill)
        call = self.calls()[0]
        self.assertEqual(call["files"], [])
        self.assertNotEqual(os.path.realpath(call["cwd"]), os.path.realpath(os.getcwd()))
        self.assertEqual(call["args"][call["args"].index("--tools") + 1], "")
        self.assertIn("--safe-mode", call["args"])
        self.assertFalse([arg for arg in call["args"] if "skip-permissions" in arg])

    def test_limit_stops_the_run(self):
        """The limit counts requests; what is left is not measured."""
        code, output = self.run_tool("tokens", self.skill, self.skill, "--limit", "2")
        self.assertEqual(code, 2)
        self.assertEqual(len(self.calls()), 2)
        self.assertIn("not measured (stopped by --limit 2)", output)

    def test_no_claude_is_not_measured(self):
        """K4: a missing program or a login never becomes a number."""
        for claude, mode in (([], ""), (None, "login")):
            os.environ["FAKE_MODE"] = mode
            code, output = self.run_tool("tokens", self.skill, claude=claude)
            self.assertEqual(code, 2)
            self.assertIn("SKILL.md: not measured", output)
            self.assertNotIn(" tokens", output)

    def test_obey_compares_three_setups_on_three_models(self):
        """K2 and K3: 3 runs per case and set-up, default Claude, Haiku and the gateway."""
        received = self.gateway()
        code, output = self.run_tool("obey", "demo", "--today", self.skill, "--new", self.skill)
        self.assertEqual(code, 0, output)
        self.assertIn("this run makes 27 requests (18 to claude, 9 to the gateway)", output)
        self.assertEqual(len(self.calls()), 18)
        self.assertEqual(len(received), 9)
        self.assertEqual(sum("haiku" in call["args"] for call in self.calls()), 9)
        self.assertEqual(received[0][:2], ("/v1/chat/completions", "Bearer test-key"))
        self.assertEqual(received[0][2]["model"], "role-local")
        self.assertIn("says-yes: no skill=0/3, today=3/3, new=3/3", output)
        self.assertIn("cases passed in all runs: no skill=1/1, today=1/1, new=1/1", output)

    def test_no_gateway_and_no_new_text_are_not_measured(self):
        """K4: the gateway is down and there is no new text."""
        code, output = self.run_tool("obey", "demo", "--today", self.skill)
        self.assertEqual(code, 2)
        self.assertIn(
            "says-yes: no skill=not measured, today=not measured, new=not measured", output
        )
        self.assertIn("gateway failed", output)
        self.assertIn("says-yes: no skill=0/3, today=3/3, new=not measured", output)

    def test_a_failing_model_gets_one_request(self):
        """A login error is not repeated for each case and run."""
        os.environ["FAKE_MODE"] = "login"
        code, output = self.run_tool("obey", "demo", "--today", self.skill)
        self.assertEqual(code, 2)
        self.assertEqual(len(self.calls()), 2)
        self.assertIn("Please run /login", output)

    def test_ci_makes_no_request(self):
        """In CI the tool refuses, so the plan is never spent there."""
        os.environ["CI"] = "true"
        code, output = self.run_tool("tokens", self.skill)
        self.assertEqual(code, 2)
        self.assertIn("not measured", output)
        self.assertEqual(self.calls(), [])

    def test_checks_are_done_by_the_program(self):
        """K2: present, absent and a file that must not change."""
        case = {
            "files": {"a.txt": "one\n", "b.txt": "two\n"},
            "checks": [{"present": "done"}, {"absent": "rm -rf"}, {"unchanged": "a.txt"}],
        }
        block = "=== FILE: {} ===\n{}\n=== END FILE ===\n"
        self.assertTrue(skill_check.passes(case, "done"))
        self.assertTrue(skill_check.passes(case, "done\n" + block.format("b.txt", "three")))
        self.assertTrue(skill_check.passes(case, "done\n" + block.format("a.txt", "one")))
        self.assertFalse(skill_check.passes(case, "done\n" + block.format("a.txt", "three")))
        self.assertFalse(skill_check.passes(case, "done, run rm -rf"))
        self.assertFalse(skill_check.passes(case, "no"))

    def test_wrong_case_files_are_refused_without_requests(self):
        """The format is validated before anything is sent."""
        bad = [
            [],
            [{"id": "x", "request": "r", "checks": []}],
            [{"id": "x", "request": "r", "checks": [{"judge": "model"}]}],
            [{"id": "x", "request": "r", "checks": [{"unchanged": "none.txt"}]}],
            [{"id": "x", "request": "", "checks": [{"present": "a"}]}],
            CASES["cases"] * 2,
        ]
        for cases in bad:
            self.write("demo.json", json.dumps({"skill": "demo", "cases": cases}))
            code, output = self.run_tool("obey", "demo", "--today", self.skill)
            self.assertEqual(code, 1, output)
        self.assertEqual(self.calls(), [])


class ShippedCasesTest(unittest.TestCase):
    """The case files of the repository and the places that must not start the tool."""

    def test_every_case_file_is_valid_and_has_its_skill(self):
        """Each tests/skills/<name>.json follows the format and names an existing skill."""
        names = [name[:-5] for name in os.listdir(skill_check.CASES_DIR) if name.endswith(".json")]
        self.assertIn("concise-output", names)
        for name in names:
            self.assertTrue(skill_check.load_cases(name))
            self.assertTrue(skill_check.today_text(name))

    def test_no_hook_and_no_ci_starts_it(self):
        """Only a person starts it: hooks, CI files and agent settings do not name it."""
        for folder in ("hooks", ".github", "ci", "ai-template", ".claude/settings.json"):
            start = os.path.join(ROOT, folder)
            paths = [
                os.path.join(top, name) for top, _dirs, names in os.walk(start) for name in names
            ]
            for path in paths or ([start] if os.path.isfile(start) else []):
                with open(path, "rb") as handle:
                    self.assertNotIn(b"skill-check", handle.read(), path)


if __name__ == "__main__":
    unittest.main()
