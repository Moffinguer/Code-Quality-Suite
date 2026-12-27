"""Unit tests for the PG2 OpenCode permissions of the agents (8.0.0).

scripts/ai-sync.sh generates one OpenCode agent per Claude subagent (.opencode/agents). This test
runs the generator on a scratch repository built from the tracked agent templates, then compares
the PG1 GitHub commands command by command: each deny and allow command of the Claude settings
template (`Bash(<cmd>:*)`) must reach every OpenCode agent as the pattern `<cmd>*` with the same
verdict. OpenCode applies the last matching pattern, so the effective verdict is what is checked.

python3 -m unittest tests.unit.test_perms_opencode -v
"""

import fnmatch
import importlib.util
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
AGENTS = os.path.join(ROOT, "ai-template", ".claude", "agents")
OPENCODE_CONFIG = os.path.join(ROOT, "ai-template", "opencode.json")
SETTINGS = os.path.join(ROOT, "ai-template", ".claude", "settings.json")
SYNC = os.path.join(ROOT, "scripts", "ai-sync.sh")
QS_COMMON = os.path.join(ROOT, "scripts", "qs-common.sh")
QS_LINK = os.path.join(ROOT, "scripts", "qs-link.sh")
PERMS_GH = os.path.join(ROOT, "tests", "unit", "test_perms_gh.py")

# One line of a generated agent's permission.bash block: four spaces, quoted pattern, verdict.
RULE_LINE = re.compile(r'^    "(?P<pattern>[^"]+)": (?P<verdict>allow|deny)$')


def load_perms_gh():
    """Load the PG1 command lists from tests/unit/test_perms_gh.py without importing the package.

    Parameters: none. Returns: the module object of test_perms_gh.py (PG1_DENY, PG1_ALLOW,
    prefix_entry, load_permissions and TEMPLATE are read from it).
    Errors: raises ImportError when the file cannot be loaded.
    """
    spec = importlib.util.spec_from_file_location("test_perms_gh", PERMS_GH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


PERMS = load_perms_gh()


def opencode_pattern(command):
    """Return the OpenCode permission pattern of a PG1 command (the Claude prefix without ':*').

    Parameters: command, the command text without the Bash wrapper (e.g. "gh run view").
    Returns: the pattern string "<command>*".
    Errors: none.
    """
    return command + "*"


def probe_commands(command):
    """Return the two command texts used to probe one PG1 command: bare and with an argument.

    Parameters: command, the PG1 command text (e.g. "gh pr view").
    Returns: a list with the bare command and the command followed by " --probe".
    Errors: none.
    """
    return [command, command + " --probe"]


def generate_agents(scratch, edit_settings=None):
    """Run a copy of scripts/ai-sync.sh on a scratch suite and a scratch project.

    The scratch suite mirrors the layout the script reads (scripts/ai-sync.sh, scripts/qs-common.sh
    and ai-template/.claude/settings.json), so a drift check can edit the copied settings without
    touching the tracked file. The scratch project gets the tracked agent templates.

    Parameters: scratch, an empty directory; edit_settings, optional callable that receives the
    parsed settings dict of the copied template and changes it in place.
    Returns: the path of the generated .opencode/agents directory inside the scratch project.
    Errors: raises subprocess.CalledProcessError when the generator fails, OSError when a file
    cannot be copied or written.
    """
    suite = os.path.join(scratch, "suite")
    os.makedirs(os.path.join(suite, "scripts"))
    os.makedirs(os.path.join(suite, "ai-template", ".claude"))
    shutil.copy(SYNC, os.path.join(suite, "scripts"))
    shutil.copy(QS_COMMON, os.path.join(suite, "scripts"))
    shutil.copy(QS_LINK, os.path.join(suite, "scripts"))
    shutil.copy(os.path.join(ROOT, "scripts", "opencode-merge.py"), os.path.join(suite, "scripts"))
    with open(SETTINGS, encoding="utf-8") as handle:
        settings = json.load(handle)
    if edit_settings is not None:
        edit_settings(settings["permissions"])
    with open(
        os.path.join(suite, "ai-template", ".claude", "settings.json"), "w", encoding="utf-8"
    ) as handle:
        json.dump(settings, handle)
    project = os.path.join(scratch, "project")
    agents = os.path.join(project, ".claude", "agents")
    os.makedirs(agents)
    for name in os.listdir(AGENTS):
        shutil.copy(os.path.join(AGENTS, name), agents)
    shutil.copy(OPENCODE_CONFIG, project)
    probe = os.path.join(project, ".agents", "skills", "probe")
    os.makedirs(probe)
    with open(os.path.join(probe, "SKILL.md"), "w", encoding="utf-8") as handle:
        handle.write("probe\n")
    subprocess.run(
        ["bash", os.path.join(suite, "scripts", "ai-sync.sh"), project],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    return os.path.join(project, ".opencode", "agents")


def read_bash_rules(path):
    """Return the ordered permission.bash entries of one generated OpenCode agent file.

    Parameters: path, absolute path of a generated agent file (.opencode/agents/<name>.md).
    Returns: list of (pattern, verdict) tuples in file order; empty when there is no bash block.
    Errors: OSError when the file cannot be read.
    """
    rules = []
    in_bash = False
    fences = 0
    with open(path, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.rstrip("\n")
            if line == "---":
                fences += 1
                if fences == 2:
                    break
            if line == "  bash:":
                in_bash = True
                continue
            if in_bash:
                match = RULE_LINE.match(line)
                if match:
                    rules.append((match.group("pattern"), match.group("verdict")))
    return rules


def effective_verdict(rules, command):
    """Return the verdict OpenCode applies to a command: the last matching pattern wins.

    Parameters: rules, ordered (pattern, verdict) tuples; command, the command text to check.
    Returns: "allow", "deny", or None when no pattern matches.
    Errors: none.
    """
    verdict = None
    for pattern, value in rules:
        if fnmatch.fnmatchcase(command, pattern):
            verdict = value
    return verdict


class TestPermsOpenCode(unittest.TestCase):
    """Every generated OpenCode agent carries the PG1 deny and allow commands, as Claude does."""

    @classmethod
    def setUpClass(cls):
        """Generate the OpenCode agents once and load the Claude template permissions.

        Parameters: cls, the test class. Returns: none. Errors: skips the class when bash is not
        available (the generator is a shell script); a generator failure fails the setup.
        """
        if shutil.which("bash") is None:
            raise unittest.SkipTest("bash is needed to run scripts/ai-sync.sh")
        cls.scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.scratch.cleanup)
        cls.agents_dir = generate_agents(cls.scratch.name)
        cls.claude = PERMS.load_permissions(PERMS.TEMPLATE)
        cls.agent_rules = {}
        for name in sorted(os.listdir(cls.agents_dir)):
            cls.agent_rules[name] = read_bash_rules(os.path.join(cls.agents_dir, name))

    def test_agents_generated_with_bash_rules(self):
        """Every agent has a permission.bash block, so the PG1 entries can reach it."""
        self.assertTrue(self.agent_rules, "no OpenCode agent generated")
        for name, rules in self.agent_rules.items():
            with self.subTest(agent=name):
                self.assertTrue(rules, "no bash permission block")

    def test_pg1_deny_commands_match_claude(self):
        """Each PG1 deny command is in the Claude deny list and is denied for every agent."""
        for command in PERMS.PG1_DENY:
            self.assertIn(PERMS.prefix_entry(command), self.claude["deny"])
            for name, rules in self.agent_rules.items():
                for probe in probe_commands(command):
                    with self.subTest(agent=name, command=probe):
                        self.assertEqual(effective_verdict(rules, probe), "deny")

    def test_pg1_allow_commands_match_claude(self):
        """Each PG1 allow command is in the Claude allow list and is allowed for every agent."""
        for command in PERMS.PG1_ALLOW:
            self.assertIn(PERMS.prefix_entry(command), self.claude["allow"])
            for name, rules in self.agent_rules.items():
                for probe in probe_commands(command):
                    with self.subTest(agent=name, command=probe):
                        self.assertEqual(effective_verdict(rules, probe), "allow")

    def test_no_extra_gh_entries(self):
        """The gh entries of each OpenCode agent are exactly the PG1 allow and deny commands."""
        expected = sorted(
            [(opencode_pattern(c), "allow") for c in PERMS.PG1_ALLOW]
            + [(opencode_pattern(c), "deny") for c in PERMS.PG1_DENY if c.startswith("gh ")]
        )
        for name, rules in self.agent_rules.items():
            with self.subTest(agent=name):
                gh_entries = sorted(entry for entry in rules if entry[0].startswith("gh "))
                self.assertEqual(gh_entries, expected)

    def test_new_claude_deny_reaches_opencode(self):
        """Drift check: a gh deny added to a copy of the Claude settings reaches every agent."""
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)

        def add_deny(perms):
            """Append one new gh deny to the copied settings permissions, in place."""
            perms["deny"].append("Bash(gh gist delete:*)")

        agents_dir = generate_agents(scratch.name, add_deny)
        for name in sorted(os.listdir(agents_dir)):
            rules = read_bash_rules(os.path.join(agents_dir, name))
            with self.subTest(agent=name):
                self.assertIn(("gh gist delete*", "deny"), rules)
                self.assertEqual(effective_verdict(rules, "gh gist delete --force"), "deny")


if __name__ == "__main__":
    unittest.main()
