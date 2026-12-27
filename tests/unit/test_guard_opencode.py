"""Unit tests of the OpenCode guard: the plugin and the denied commands of the generated agents.

The plugin runs under Node, taken from the QS_NODE variable or the PATH; those tests are skipped
without it. An Electron program serves as QS_NODE too.

python3 -m unittest tests.unit.test_guard_opencode -v
"""

import importlib.util
import json
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PLUGIN = os.path.join(ROOT, "ai-template", ".opencode", "plugins", "qs-guard.js")
NODE = os.environ.get("QS_NODE") or shutil.which("node")
STRICT = '{"mode": "block", "exclude": []}'
WEAK = '{"mode": "off", "exclude": []}'

HARNESS = """
import { readFileSync } from "node:fs";
const [file, directory, version] = process.argv.slice(2);
const plugin = (await import("./qs-guard.mjs")).default;
const warnings = [];
console.warn = (message) => warnings.push(message);
let run;
if (version === "1") {
  const hooks = await plugin.server({ directory });
  await hooks.config({ shell: "/bin/bash" });
  run = (tool, args) => hooks["tool.execute.before"]({ tool }, { args });
} else {
  let hook;
  await plugin.setup({
    location: { directory },
    tool: { hook: async (name, callback) => { hook = callback; } },
  });
  run = (tool, input) => hook({ tool, input });
}
const refusals = [];
for (const [tool, args] of JSON.parse(readFileSync(file, "utf8"))) {
  try {
    await run(tool, args);
    refusals.push("");
  } catch (error) {
    refusals.push(error.message);
  }
}
process.stdout.write(JSON.stringify({ refusals, warnings }));
"""


def load_perms():
    """Load the helpers of test_perms_opencode.py.

    Returns: its module object.
    Errors: ImportError when the file cannot be loaded.
    """
    path = os.path.join(ROOT, "tests", "unit", "test_perms_opencode.py")
    spec = importlib.util.spec_from_file_location("test_perms_opencode", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


PERMS = load_perms()


def write(path, text):
    """Write text to path, creating its folder.

    Parameters: path, the file; text, its content.
    Errors: OSError when it cannot be written.
    """
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


@unittest.skipUnless(shutil.which("bash"), "bash is needed to run scripts/ai-sync.sh")
class TestDeniedCommands(unittest.TestCase):
    """The commands that Claude Code denies are denied to every OpenCode agent."""

    def test_every_claude_deny_reaches_every_agent(self):
        """Each Bash deny row of the settings template is the effective verdict of each agent."""
        with open(PERMS.SETTINGS, encoding="utf-8") as handle:
            rows = json.load(handle)["permissions"]["deny"]
        commands = [
            row[len("Bash(") : -1].removesuffix(":*").replace("*", "x")
            for row in rows
            if row.startswith("Bash(")
        ]
        self.assertIn("git nightly --cerrar", commands)
        with tempfile.TemporaryDirectory() as scratch:
            agents = PERMS.generate_agents(scratch)
            for name in sorted(os.listdir(agents)):
                rules = PERMS.read_bash_rules(os.path.join(agents, name))
                for command in commands:
                    with self.subTest(agent=name, command=command):
                        self.assertEqual(PERMS.effective_verdict(rules, command), "deny")


@unittest.skipUnless(NODE and shutil.which("bash"), "Node and bash are needed to run the plugin")
class TestPlugin(unittest.TestCase):
    """The plugin passes each call to the guard and throws what the guard refuses."""

    def setUp(self):
        """Make a project with a rules file and a plugin that points to this repository."""
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.scratch = scratch.name
        self.project = os.path.join(self.scratch, "project")
        os.makedirs(os.path.join(self.project, ".git"))
        write(os.path.join(self.project, ".quality-rules.json"), STRICT)
        write(os.path.join(self.project, "src", "a.txt"), "one\n")
        write(os.path.join(self.scratch, "harness.mjs"), HARNESS)
        self.install(ROOT.replace("\\", "/"))

    def install(self, suite):
        """Copy the plugin with the suite folder filled in, as git ia does.

        Parameters: suite, the folder that replaces <SUITE>.
        """
        with open(PLUGIN, encoding="utf-8") as handle:
            text = handle.read().replace("<SUITE>", suite)
        write(os.path.join(self.scratch, "qs-guard.mjs"), text)

    def calls(self, version, calls):
        """Run tool calls through the plugin.

        Parameters: version, the plugin API ("1" or "2"); calls, a list of (tool, arguments).
        Returns: a dict with "refusals" (one reason or "" per call) and "warnings".
        Errors: CalledProcessError when the harness fails.
        """
        listed = os.path.join(self.scratch, "calls.json")
        write(listed, json.dumps(calls))
        harness = os.path.join(self.scratch, "harness.mjs")
        done = subprocess.run(
            [NODE, harness, listed, self.project, version],
            check=True,
            capture_output=True,
            encoding="utf-8",
            env=os.environ | {"ELECTRON_RUN_AS_NODE": "1"},
        )
        return json.loads(done.stdout)

    def refused(self, version, calls):
        """Return which of the calls are refused, and check that nothing was only warned.

        Parameters: version, the plugin API; calls, a list of (tool, arguments).
        Returns: a list of booleans.
        """
        result = self.calls(version, calls)
        self.assertEqual(result["warnings"], [])
        return [bool(reason) for reason in result["refusals"]]

    def test_commands(self):
        """Both APIs refuse a forced push and let an ordinary command and other tools pass."""
        for version, tool in (("1", "bash"), ("2", "shell")):
            with self.subTest(version=version):
                calls = [
                    (tool, {"command": "git status"}),
                    (tool, {"command": "git push --force"}),
                    ("read", {"filePath": ".quality-rules.json"}),
                ]
                self.assertEqual(self.refused(version, calls), [False, True, False])

    def test_rules_file(self):
        """A weaker rules file is refused and a stricter one passes, written or edited."""
        rules = os.path.join(self.project, ".quality-rules.json")
        excluded = '{"mode": "block", "exclude": ["src/**"]}'
        calls = [
            ("write", {"filePath": rules, "content": WEAK}),
            ("write", {"filePath": rules, "content": STRICT}),
            ("edit", {"filePath": rules, "oldString": '"block"', "newString": '"off"'}),
            ("edit", {"filePath": rules, "oldString": "[]", "newString": "[]"}),
        ]
        self.assertEqual(self.refused("1", calls), [True, False, True, False])
        calls = [("write", {"path": ".quality-rules.json", "content": excluded})]
        self.assertEqual(self.refused("2", calls), [True])

    def test_inexact_edit(self):
        """An edit that OpenCode would match loosely is refused on a protected file only."""
        loose = {"oldString": '"mode":   "block"', "newString": '"mode": "off"'}
        result = self.calls(
            "1",
            [
                ("edit", {"filePath": ".quality-rules.json", **loose}),
                ("edit", {"filePath": "src/a.txt", **loose}),
            ],
        )
        self.assertIn("use write", result["refusals"][0])
        self.assertEqual(result["refusals"][1], "")

    def test_patches(self):
        """A patch is refused when it changes, removes or moves a protected file."""
        patches = [
            "*** Update File: .quality-rules.json\n@@\n-a\n+b",
            "*** Delete File: .quality-rules.json",
            "*** Update File: .quality-rules.json\n*** Move to: src/old.json",
            "*** Add File: src/b.txt\n+two\n*** Update File: src/a.txt\n@@\n-one\n+two",
        ]
        calls = [("apply_patch", {"patchText": text}) for text in patches]
        self.assertEqual(self.refused("1", calls), [True, True, True, False])

    def test_missing_guard_warns_and_passes(self):
        """A guard that cannot run lets the call pass and says so."""
        self.install(os.path.join(self.scratch, "gone").replace("\\", "/"))
        result = self.calls("2", [("shell", {"command": "git push --force"})])
        self.assertEqual(result["refusals"], [""])
        self.assertIn("let it pass", result["warnings"][0])


if __name__ == "__main__":
    unittest.main()
