"""Unit tests for the PreToolUse guard installed by ai-template.

The hook is run as Claude Code runs it: a process that reads the call as JSON on stdin and
answers with its exit status (2 refuses) and stderr.

python3 -m unittest tests.unit.test_guard_hooks -v
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HOOK = os.path.join(ROOT, "ai-template", ".claude", "hooks", "qs_guard.py")

ORDINARY = [
    "git status --short && git diff --stat",
    "git add -A && git commit -m 'fix: keep --no-verify out of the docs'",
    'git commit -am "docs: explain git reset --hard"',
    "git commit -F - <<'EOF'\nfix: x\n\nDo not git push --force here.\nEOF",
    "git commit -m \"$(cat <<'EOF'\nfix: don't run git clean -f (ever)\nEOF\n)\"",
    "git log --oneline -n 5 && git show HEAD~1",
    "git push origin HEAD:refs/heads/topic",
    "git push -n -u origin topic",
    "git clean -ndX",
    "git reset HEAD file.txt",
    "git reset --soft HEAD~1",
    "git checkout -b topic && git switch -",
    "git restore --staged .",
    "git config --get core.hooksPath",
    "rm -rf build dist/*.whl node_modules/",
    "cd sub && rm -rf out ../build",
    "rm -f notes.txt && rm -rf /tmp/qs-scratch",
    'd=$(mktemp -d) && cp -r sub "$d" && rm -rf "$d"',
    "grep -rn 'rm -rf /' . 2>/dev/null | head -20 # git push -f",
    "cat .quality-rules.json > /tmp/rules.json && sed -n 1p .claude/settings.json",
    "echo done 2>&1 | tee build.log",
    'bash -c "cd sub && git status"',
]

DESTRUCTIVE = [
    "git reset --hard",
    "git reset --hard HEAD~1",
    "cd sub && git reset --hard",
    "git -C . reset --hard origin/main",
    "GIT_PAGER=cat git reset --hard",
    "true; git checkout -- .",
    "git checkout HEAD -- .",
    "git restore .",
    "git clean -fd",
    "git clean --force",
    "git push --force",
    "git push -uf origin topic",
    "git push --force-with-lease=topic origin topic",
    "git push origin +topic",
    "git push --no-verify",
    "git commit --no-verify -m x",
    "git commit -anm x",
    "git -c core.hooksPath=/dev/null commit -m x",
    "git config core.hooksPath /dev/null",
    'echo "$(git push -f)"',
    'bash -lc "git clean -f"',
    "if true; then git push --mirror; fi",
    "rm -rf .git",
    "rm -fr sub/../.git/refs",
    "rm -rf .",
    "rm -rf *",
    "rm -rf ..",
    "rm -rf /srv/other",
    "sudo rm --recursive ~/Documents",
    'rm -rf "$UNSET_FOLDER/x"',
    "cd /srv && rm -rf other",
    "echo '{}' > .quality-rules.json",
    "cd sub && cat x >> ../.quality-rules.json",
    "sed -i 's/block/off/' .quality-rules.json",
    "cp /tmp/x .claude/settings.json",
    "echo x | tee .git/hooks/pre-commit",
    "rm -rf .claude",
    "mv .quality-rules.json rules.bak",
]

RULES = {
    "level": "standard",
    "exclude": ["vendor/**"],
    "commit": {"subject_max": 50},
    "branches": {"enforce": "block"},
    "languages": {
        "python": {
            "enabled": True,
            "analysis": {
                "ruff": {"enabled": True, "rules": {"lint": {"select": ["E"], "ignore": ["E1"]}}}
            },
        }
    },
}

STRICTER = [
    ('"standard"', '"strict"'),
    ('"subject_max": 50', '"subject_max": 40'),
    ('["vendor/**"]', "[]"),
    ('["E"]', '["E", "F"]'),
    ('["E1"]', "[]"),
    ('"enforce": "block"', '"enforce": "block", "protected": ["main", "master", "develop", "x"]'),
    ('"level": "standard"', '"level": "standard", "tests": {"commands": ["make test"]}'),
    ('"level": "standard"', '"level": "standard", "agents": {"max": 12}'),
]

WEAKER = [
    ('"standard"', '"syntax"'),
    ('"subject_max": 50', '"subject_max": 72'),
    ('"subject_max": 50', '"subject_max": 50, "conventional": false'),
    ('["vendor/**"]', '["vendor/**", "src/**"]'),
    ('["E"]', "[]"),
    ('["E1"]', '["E1", "F401"]'),
    ('"enforce": "block"', '"enforce": "warn"'),
    ('"enforce": "block"', '"enforce": "block", "flow": "merge"'),
    ('"enabled": true, "analysis"', '"enabled": false, "analysis"'),
    ('"ruff": {"enabled": true,', '"ruff": {"args": ["--exit-zero"], "enabled": true,'),
    ('"level": "standard"', '"level": "standard", "global": {"gitleaks": {"enabled": false}}'),
    ('"level": "standard"', '"level": "standard",,'),
]


def git(folder, *args):
    """Run git in folder with a fixed identity; raise on failure."""
    identity = ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "core.hooksPath="]
    subprocess.run(["git", "-C", folder, *identity, *args], check=True, capture_output=True)


def write(path, text):
    """Write text to path, creating its folders."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


class GuardCase(unittest.TestCase):
    """A scratch project with one uncommitted change."""

    @classmethod
    def setUpClass(cls):
        """Create the project once; the guard never changes it."""
        cls.base = os.path.realpath(tempfile.mkdtemp(prefix="guard with space "))
        cls.project = os.path.join(cls.base, "project")
        write(os.path.join(cls.project, "sub", "file.txt"), "one\n")
        write(os.path.join(cls.project, ".quality-rules.json"), json.dumps(RULES))
        git(cls.project, "init", "-q")
        git(cls.project, "add", "-A")
        git(cls.project, "commit", "-qm", "init")
        write(os.path.join(cls.project, "sub", "file.txt"), "two\n")

    @classmethod
    def tearDownClass(cls):
        """Remove the scratch folder."""
        shutil.rmtree(cls.base, ignore_errors=True)

    def call(self, tool, args, raw=None):
        """Run the hook for one tool call; return the finished process."""
        payload = {"tool_name": tool, "tool_input": args, "cwd": self.project}
        return subprocess.run(
            [sys.executable, "-IB", HOOK],
            input=json.dumps(payload) if raw is None else raw,
            capture_output=True,
            text=True,
            env={**os.environ, "CLAUDE_PROJECT_DIR": self.project},
            check=False,
        )

    def verdict(self, tool, args, status):
        """Assert the exit status of one call, showing the hook output when it differs."""
        done = self.call(tool, args)
        self.assertEqual(done.returncode, status, f"{args}: {done.stdout}{done.stderr}")


class TestCommands(GuardCase):
    """H2 and the shell part of H1."""

    def test_ordinary_commands_pass(self):
        """Daily commands are never refused."""
        for command in ORDINARY:
            with self.subTest(command=command):
                self.verdict("Bash", {"command": command}, 0)

    def test_destructive_commands_are_refused(self):
        """Each command that loses work, skips hooks or writes a protected file exits 2."""
        for command in DESTRUCTIVE:
            with self.subTest(command=command):
                self.verdict("Bash", {"command": command}, 2)

    def test_reset_passes_without_changes(self):
        """A hard reset of a clean work tree loses nothing."""
        clean = os.path.join(self.base, "clean")
        os.makedirs(clean, exist_ok=True)
        git(clean, "init", "-q")
        self.verdict("Bash", {"command": f"git -C '{clean}' reset --hard"}, 0)

    def test_powershell(self):
        """PowerShell quoting and Remove-Item are read too."""
        for command, status in (
            ("Remove-Item -Recurse -Force .\\sub\\out", 0),
            ("git commit -m @'\nrm -rf / and git push -f\n'@", 0),
            ("Remove-Item -Recurse -Force .git", 2),
            ("git status; git push --force", 2),
            ("Set-Content .quality-rules.json '{}'", 2),
        ):
            with self.subTest(command=command):
                self.verdict("PowerShell", {"command": command}, status)


class TestEdits(GuardCase):
    """H1 on the edit tools."""

    def edit(self, old, new, status):
        """Assert the verdict of one Edit of the rules file."""
        path = os.path.join(self.project, ".quality-rules.json")
        args = {"file_path": path, "old_string": old, "new_string": new}
        with self.subTest(old=old, new=new):
            self.verdict("Edit", args, status)

    def test_stricter_edits_pass(self):
        """A change that only tightens the rules is allowed."""
        for old, new in STRICTER:
            self.edit(old, new, 0)

    def test_the_number_of_agents_is_free(self):
        """agents.max may go up or down, whatever it was before."""
        path = os.path.join(self.project, ".quality-rules.json")
        for number in (1, 4, 12):
            content = json.dumps({**RULES, "agents": {"max": number}})
            with self.subTest(number=number):
                self.verdict("Write", {"file_path": path, "content": content}, 0)

    def test_weaker_edits_are_refused(self):
        """A change that relaxes the rules, or that cannot be judged, is refused."""
        for old, new in WEAKER:
            self.edit(old, new, 2)

    def test_message_and_other_tools(self):
        """Write and MultiEdit are judged too, and the refusal says to ask the person."""
        path = os.path.join(self.project, ".quality-rules.json")
        done = self.call("Write", {"file_path": path, "content": "{}"})
        self.assertEqual(done.returncode, 2)
        self.assertIn("person", done.stderr)
        edits = [{"old_string": '"block"', "new_string": '"off"'}]
        self.verdict("MultiEdit", {"file_path": path, "edits": edits}, 2)
        self.verdict("Write", {"file_path": path, "content": json.dumps(RULES, indent=4)}, 0)

    def test_settings(self):
        """Only new deny or ask rows and removed allow rows pass in the agent settings."""
        path = os.path.join(self.project, ".claude", "settings.local.json")
        for data, status in (
            ({"permissions": {"deny": ["Bash(x:*)"]}}, 0),
            ({"permissions": {"ask": ["Bash(x:*)"]}}, 0),
            ({"permissions": {"allow": ["Bash(x:*)"]}}, 2),
            ({"permissions": {"defaultMode": "bypassPermissions"}}, 2),
            ({"disableAllHooks": True}, 2),
        ):
            with self.subTest(data=data):
                self.verdict("Write", {"file_path": path, "content": json.dumps(data)}, status)

    def test_opencode_permissions(self):
        """opencode.json may change, its permissions only towards deny."""
        path = os.path.join(self.project, "opencode.json")
        for text, status in (
            ('{ // mine\n "model": "a/b" }', 0),
            ('{"permission": {"bash": {"rm*": "deny"}}}', 0),
            ('{"permission": {"bash": "allow"}}', 2),
        ):
            with self.subTest(text=text):
                self.verdict("Write", {"file_path": path, "content": text}, status)

    def test_opencode_plugin_entries(self):
        """An agent cannot switch the guard off with a plugin entry of the configuration."""
        for name in ("opencode.json", "opencode.jsonc"):
            path = os.path.join(self.project, name)
            for text in (
                '{"plugins": ["-qs-guard"]}',
                '{"plugin": []  , "plugins": ["x"]}',
                '{"plugin": ["other"]}',
            ):
                with self.subTest(name=name, text=text):
                    self.verdict("Write", {"file_path": path, "content": text}, 2)
        kept = os.path.join(self.project, "opencode.json")
        write(kept, '{"plugin": ["mine"]}')
        self.addCleanup(os.remove, kept)
        same = '{"plugin": ["mine"], "model": "a/b"}'
        self.verdict("Write", {"file_path": kept, "content": same}, 0)

    def test_hooks_and_other_files(self):
        """Hook folders and the installed suite are protected; ordinary files are not."""
        own = os.path.join(self.project, ".git", "hooks", "pre-commit")
        self.verdict("Write", {"file_path": own, "content": ""}, 2)
        self.verdict("Write", {"file_path": HOOK, "content": ""}, 2)
        new = os.path.join(self.project, ".claude", "hooks", "mine.sh")
        self.verdict("Write", {"file_path": new, "content": ""}, 0)
        other = os.path.join(self.project, "sub", "file.txt")
        self.verdict("Write", {"file_path": other, "content": "x"}, 0)

    def test_opencode_plugins(self):
        """The installed OpenCode plugin cannot be edited or removed; a new one may be added."""
        folder = os.path.join(self.project, ".opencode", "plugins")
        write(os.path.join(folder, "qs-guard.js"), "guard\n")
        self.addCleanup(shutil.rmtree, os.path.join(self.project, ".opencode"))
        own = os.path.join(folder, "qs-guard.js")
        self.verdict("Write", {"file_path": own, "content": ""}, 2)
        self.verdict("Write", {"file_path": os.path.join(folder, "mine.js"), "content": ""}, 0)
        for command in ("rm .opencode/plugins/qs-guard.js", "mv .opencode off"):
            with self.subTest(command=command):
                self.verdict("Bash", {"command": command}, 2)

    def test_a_broken_call_warns_and_passes(self):
        """H3: when the hook itself fails the call goes on, with a message."""
        done = self.call("Bash", {}, raw="not json")
        self.assertEqual(done.returncode, 0)
        self.assertIn("systemMessage", json.loads(done.stdout))


if __name__ == "__main__":
    unittest.main()
