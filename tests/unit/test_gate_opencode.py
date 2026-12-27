"""Unit tests of the OpenCode quality gate plugin.

The plugin runs under Node, taken from the QS_NODE variable or the PATH; the tests are skipped
without it. An Electron program serves as QS_NODE too. A fake suite stands for the gate.

python3 -m unittest tests.unit.test_gate_opencode -v
"""

import json
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PLUGIN = os.path.join(ROOT, "ai-template", ".opencode", "plugins", "qs-gate.js")
SETTINGS = os.path.join(ROOT, "ai-template", ".claude", "settings.json")
NODE = os.environ.get("QS_NODE") or shutil.which("node")

FAKE_GATE = """#!/usr/bin/env bash
input="$(cat)"
printf '%s %s\\n' "$1" "$input" >>"$(dirname "$0")/calls.log"
case "$input" in
*bad*)
    echo "Quality gate findings: line 1" >&2
    exit 2
    ;;
*broken*)
    echo "no docker" >&2
    exit 1
    ;;
esac
"""

HARNESS = """
import { readFileSync } from "node:fs";
const [file, directory, version] = process.argv.slice(2);
const plugin = (await import("./qs-gate.mjs")).default;
const warnings = [];
console.warn = (message) => warnings.push(message);
let run;
if (version === "1") {
  const hooks = await plugin.server({ directory });
  run = async (tool, args) => {
    const output = { output: "done" };
    await hooks["tool.execute.after"]({ tool, args }, output);
    return output.output;
  };
} else {
  let hook;
  await plugin.setup({
    location: { directory },
    tool: { hook: async (name, callback) => { hook = callback; } },
  });
  run = async (tool, input, status = "completed") => {
    const event = { tool, input, status, result: { content: [{ type: "text", text: "done" }] } };
    await hook(event);
    return event.result.content.map((item) => item.text).join("\\n\\n");
  };
}
const results = [];
for (const call of JSON.parse(readFileSync(file, "utf8"))) {
  results.push(await run(...call));
}
process.stdout.write(JSON.stringify({ results, warnings }));
"""


def write(path, text):
    """Write text to path, creating its folder.

    Parameters: path, the file; text, its content.
    Errors: OSError when it cannot be written.
    """
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


class TestSameCommand(unittest.TestCase):
    """The plugin runs what the Claude Code hook runs."""

    def test_command_of_the_claude_hook(self):
        """The script and the option are those of the PostToolUse hook of the settings."""
        with open(SETTINGS, encoding="utf-8") as handle:
            hooks = json.load(handle)["hooks"]["PostToolUse"]
        with open(PLUGIN, encoding="utf-8") as handle:
            text = handle.read()
        self.assertEqual(hooks[0]["hooks"][0]["command"], 'bash "<SUITE>/scripts/qs-run.sh" --hook')
        self.assertIn('const GATE = "<SUITE>/scripts/qs-run.sh";', text)
        self.assertIn('[GATE, "--hook"]', text)


@unittest.skipUnless(NODE and shutil.which("bash"), "Node and bash are needed to run the plugin")
class TestPlugin(unittest.TestCase):
    """The plugin gives the agent what the gate says about each changed file."""

    def setUp(self):
        """Make a project, a fake suite and a plugin that points to it."""
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.scratch = os.path.realpath(scratch.name)
        self.project = os.path.join(self.scratch, "project")
        self.suite = os.path.join(self.scratch, "suite")
        os.makedirs(self.project)
        write(os.path.join(self.suite, "scripts", "qs-run.sh"), FAKE_GATE)
        write(os.path.join(self.scratch, "harness.mjs"), HARNESS)
        self.install(self.suite)

    def install(self, suite):
        """Copy the plugin with the suite folder filled in, as git ia does.

        Parameters: suite, the folder that replaces <SUITE>.
        """
        with open(PLUGIN, encoding="utf-8") as handle:
            text = handle.read().replace("<SUITE>", suite.replace("\\", "/"))
        write(os.path.join(self.scratch, "qs-gate.mjs"), text)

    def calls(self, version, calls):
        """Run finished tool calls through the plugin.

        Parameters: version, the plugin API ("1" or "2"); calls, a list of (tool, arguments) with,
        for API 2, an optional status.
        Returns: a dict with "results" (the text of each result) and "warnings".
        Errors: CalledProcessError when the harness fails.
        """
        listed = os.path.join(self.scratch, "calls.json")
        write(listed, json.dumps(calls))
        done = subprocess.run(
            [NODE, os.path.join(self.scratch, "harness.mjs"), listed, self.project, version],
            check=True,
            capture_output=True,
            encoding="utf-8",
            env=os.environ | {"ELECTRON_RUN_AS_NODE": "1"},
        )
        return json.loads(done.stdout)

    def checked(self):
        """Return the files that the fake gate received, and check the option of each run.

        Returns: a list of paths relative to the project, with "/" separators.
        """
        log = os.path.join(self.suite, "scripts", "calls.log")
        if not os.path.exists(log):
            return []
        files = []
        with open(log, encoding="utf-8") as handle:
            for line in handle:
                option, _, text = line.partition(" ")
                self.assertEqual(option, "--hook")
                path = json.loads(text)["tool_input"]["file_path"]
                self.assertTrue(os.path.isabs(path))
                files.append(os.path.relpath(path, self.project).replace("\\", "/"))
        return files

    def test_findings_reach_the_agent(self):
        """Both APIs add the findings to the result and leave a clean result alone."""
        for version in ("1", "2"):
            with self.subTest(version=version):
                result = self.calls(
                    version,
                    [("write", {"filePath": "bad.py"}), ("edit", {"path": "good.py"})],
                )
                self.assertEqual(
                    result["results"], ["done\n\nQuality gate findings: line 1", "done"]
                )
                self.assertEqual(result["warnings"], [])
        self.assertEqual(self.checked(), ["bad.py", "good.py"] * 2)

    def test_patch(self):
        """A patch is checked on each added, changed or moved file, not on a removed one."""
        patch = (
            "*** Begin Patch\r\n*** Add File: a.py\r\n+*** Add File: no.py\r\n"
            "*** Update File: old.py\r\n*** Move to: src/bad.py\r\n"
            "*** Delete File: gone.py\r\n*** End Patch"
        )
        result = self.calls("1", [("apply_patch", {"patchText": patch})])
        self.assertEqual(self.checked(), ["a.py", "old.py", "src/bad.py"])
        self.assertEqual(result["results"], ["done\n\nQuality gate findings: line 1"])

    def test_nothing_to_check(self):
        """A tool that changes no file, and a failed call, do not run the gate."""
        result = self.calls(
            "2",
            [
                ("read", {"path": "bad.py"}),
                ("shell", {"command": "echo bad"}),
                ("write", {"path": "bad.py"}, "error"),
            ],
        )
        self.assertEqual(result["results"], ["done"] * 3)
        self.assertEqual(self.checked(), [])

    def test_gate_that_cannot_run_warns(self):
        """A gate that fails or is missing adds a warning and the call goes on."""
        failed = self.calls("1", [("write", {"filePath": "broken.py"})])
        self.assertIn("did not check broken.py: no docker", failed["results"][0])
        self.assertEqual(len(failed["warnings"]), 1)
        self.install(os.path.join(self.scratch, "gone"))
        missing = self.calls("2", [("write", {"path": "bad.py"})])
        self.assertIn("did not check bad.py", missing["results"][0])
        self.assertEqual(len(missing["warnings"]), 1)


if __name__ == "__main__":
    unittest.main()
