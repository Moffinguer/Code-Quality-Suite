"""Unit tests for scripts/opencode-merge.py: the permission rows added to opencode.json.

python3 -m unittest tests.unit.test_opencode_merge -v
"""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def load_merge():
    """Import scripts/opencode-merge.py, whose name is not a module name.

    Errors: ImportError when it cannot be loaded.
    """
    spec = importlib.util.spec_from_file_location("om", ROOT / "scripts" / "opencode-merge.py")
    if spec is None or spec.loader is None:
        raise ImportError("opencode-merge.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


OM = load_merge()

SETTINGS = {
    "permissions": {
        "allow": ["Bash(git status:*)"],
        "ask": ["Bash(git push:*)"],
        "deny": ["Bash(git push --force:*)", "Read(./.env)"],
    }
}


def rows(text, tool="bash"):
    """Return the (pattern, verdict) rows of one tool of a configuration, in order."""
    return list(OM.plain(text)["permission"][tool].items())


class TestMerge(unittest.TestCase):
    """The rows of the suite arrive; what the project wrote stays."""

    def test_order_and_project_rows(self):
        """Suite allows first, then the project, asks and denies; comments survive."""
        text = (
            '{\r\n  // mine\r\n  "permission": {"bash": '
            '{"*": "allow", // all\r\n "a*": "deny"}}\r\n}'
        )
        new, owned = OM.merge(SETTINGS, text, {}, "public")
        self.assertEqual(
            [name for name, _ in rows(new)],
            ["git status*", "*", "a*", "git push*", "git push --force*"],
        )
        self.assertIn("// mine", new)
        self.assertIn("// all", new)
        self.assertNotIn("\n", new.replace("\r\n", ""))
        self.assertEqual(rows(new, "read"), [(".env", "deny"), ("*/.env", "deny")])
        again, _ = OM.merge(SETTINGS, new, owned, "public")
        self.assertEqual(again, new)

    def test_project_denials_stay_effective(self):
        """An ask row of the suite never cancels a denial of the project."""
        broad, _ = OM.merge(SETTINGS, '{"permission": {"bash": {"git *": "deny"}}}', {}, "public")
        self.assertNotIn(("git push*", "ask"), rows(broad))
        narrow, _ = OM.merge(
            SETTINGS, '{"permission": {"bash": {"git push x*": "deny"}}}', {}, "public"
        )
        names = [name for name, _ in rows(narrow)]
        self.assertGreater(names.index("git push x*"), names.index("git push*"))

    def test_single_verdicts(self):
        """A single verdict of the project keeps ruling what it ruled."""
        new, _ = OM.merge(SETTINGS, '{"permission": "deny"}', {}, "public")
        self.assertEqual(rows(new), [("git push --force*", "deny")])
        self.assertEqual(OM.plain(new)["permission"]["*"], "deny")

    def test_retired_rows(self):
        """A retired suite row goes away unless it denies."""
        first, owned = OM.merge(SETTINGS, "{}", {}, "public")
        second, _ = OM.merge({"permissions": {}}, first, owned, "public")
        self.assertEqual(rows(second), [("git push --force*", "deny")])

    def test_models_of_a_regulated_project(self):
        """Gateway roles become role-local and come back when the class changes."""
        text = '{"model": "litellm/role-lead", "agent": {"a": {"model": "own/model"}}}'
        new, owned = OM.merge(SETTINGS, text, {}, "regulated")
        config = json.loads(new)
        self.assertEqual(config["model"], "litellm/role-local")
        self.assertEqual(config["small_model"], "litellm/role-local")
        self.assertEqual(config["agent"]["a"]["model"], "own/model")
        back, _ = OM.merge(SETTINGS, new, owned, "internal")
        self.assertEqual(OM.plain(back)["model"], "litellm/role-lead")
        self.assertNotIn("small_model", OM.plain(back))

    def test_data_class(self):
        """Only one of the three words counts; the template placeholder does not."""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(os.path.join(folder, "AGENTS.md"))
            for line, expected in (
                ("Data class: regulated", "regulated"),
                ("- **Data class:** Internal", "internal"),
                ("Data class: <public|internal|regulated>", "unset"),
            ):
                path.write_text(line, encoding="utf-8")
                self.assertEqual(OM.data_class_of(path), expected)

    def test_unreadable_file_is_left(self):
        """A file that is not a JSON object is not written."""
        with tempfile.TemporaryDirectory() as folder:
            dest = Path(folder, "opencode.json")
            for content in (b"{ broken", b"[1]", b"\xff\xfe"):
                dest.write_bytes(content)
                OM.merge_file(SETTINGS, dest, Path(folder, "owned.json"), "public")
                self.assertEqual(dest.read_bytes(), content)


if __name__ == "__main__":
    unittest.main()
