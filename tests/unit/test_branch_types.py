"""Unit tests for the branch types with their own base (HOTFIX to BETA) in `branches.special`."""

import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import policy  # noqa: E402

LOOSE = ("BUG", "FEAT", "EXPERIMENTAL")
TYPES = ("HOTFIX", "BACKPORT", *LOOSE, "REPRO", "SNAPSHOT", "BETA")


class RowsTest(unittest.TestCase):
    """The rows of the table and what a project may change in them."""

    def test_rows(self):
        """Place, suffix, integration and base of each type."""
        want = {
            "HOTFIX": ("version", "none", "squash", "main"),
            "BACKPORT": ("version", "none", "squash", "tag"),
            **dict.fromkeys(LOOSE, ("root", "name", "promote", "mainline")),
            "REPRO": ("root", "name", "never", "tag"),
            "SNAPSHOT": ("version", "none", "never", "parent"),
            "BETA": ("version", "n", "never", "parent"),
        }
        table = policy.special_table({})
        got = {n: tuple(table[n][p] for p in ("at", "suffix", "integrates", "from")) for n in want}
        self.assertEqual(got, want)

    def test_rules_of_own_commits(self):
        """REPRO takes only tests and documents; the copies take no commits and are deleted."""
        table = policy.special_table({})
        self.assertEqual(table["REPRO"]["types"], ["test", "docs", "chore"])
        self.assertEqual(table["REPRO"]["paths"], ["@tests", "@docs"])
        self.assertEqual(table["REPRO"]["trailers"], ["Reproduces"])
        for name in ("SNAPSHOT", "BETA"):
            row = table[name]
            self.assertEqual((row["types"], row["rebase"]), ([], False))
            self.assertEqual(row["on_release"], "delete")

    def test_older_types_have_the_parent_base(self):
        """Every other type is born from its parent."""
        table = policy.special_table({})
        self.assertEqual({p["from"] for n, p in table.items() if n not in TYPES}, {"parent"})

    def test_fixed_values(self):
        """The values the commands are built on cannot change; the others can."""
        bad = {"branches": {"special": {"FEAT": {"integrates": "squash"}, "BETA": {"at": "node"}}}}
        text = "\n".join(policy.validate(bad))
        self.assertIn("branches.special.FEAT.integrates: not configurable", text)
        self.assertIn("branches.special.BETA.at: not configurable", text)
        good = {"branches": {"special": {"HOTFIX": {"level": "strict"}}}}
        self.assertEqual(policy.validate(good), [])

    def test_disabled(self):
        """`false` takes each type out of the names and the shell export."""
        for name in TYPES:
            data = {"branches": {"special": {name: False}}}
            self.assertEqual(policy.validate(data), [], name)
            env = policy.special_env(data)
            self.assertNotIn(name, env["QS_SP_NAMES"].split())
            self.assertFalse([k for k in env if k.startswith(f"QS_SP_{name}_")], name)

    def test_older_rules_file(self):
        """A rules file whose table lacks the new rows and `from` reads them from the defaults."""
        old = {
            n: {k: v for k, v in p.items() if k != "from"}
            for n, p in policy.SPECIAL_DEFAULTS.items()
            if n not in TYPES
        }
        data = {"branches": {"special": old}}
        self.assertEqual(policy.special_table(data), policy.SPECIAL_DEFAULTS)


class ClashTest(unittest.TestCase):
    """The branches an update lists because a type now reserves their name."""

    def test_clashes(self):
        """A reserved word in another place or case is listed; a right name is not."""
        names = [
            "1.0.0/HOTFIX",
            "1.0.0/BETA-2",
            "1.0.0/ot/hotfix",
            "1.0.0/snapshot",
            "1.0.0/ot/beta-1",
            "1.0.0/ot/beta",
            "1.0.0/ot/snapshot-a",
            "unmerged/1.0.0/ot/hotfix",
            "1.0.0-beta.1/ORIGINAL",
            "develop",
        ]
        self.assertEqual(
            policy.reserved_clashes(names, {}),
            [
                ("1.0.0/ot/hotfix", "HOTFIX"),
                ("1.0.0/snapshot", "SNAPSHOT"),
                ("1.0.0/ot/beta-1", "BETA"),
            ],
        )

    def test_disabled_or_merge_flow(self):
        """Nothing is listed for a disabled type or under the merge flow."""
        names = ["1.0.0/ot/hotfix"]
        off = {"branches": {"special": {"HOTFIX": False}}}
        self.assertEqual(policy.reserved_clashes(names, off), [])
        self.assertEqual(policy.reserved_clashes(names, {"branches": {"flow": "merge"}}), [])

    def test_update_warns(self):
        """rules-upgrade names the branch on stderr and still succeeds."""
        with tempfile.TemporaryDirectory() as repo:
            git = ["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@example.com"]
            subprocess.run([*git, "init", "-q"], check=True)
            with open(os.path.join(repo, policy.RULES_NAME), "w", encoding="utf-8") as fh:
                fh.write("{}\n")
            subprocess.run([*git, "commit", "-q", "--allow-empty", "-m", "x"], check=True)
            subprocess.run([*git, "branch", "1.0.0/ot/hotfix"], check=True)
            script = os.path.join(ROOT, "engine", "policy.py")
            res = subprocess.run(
                [sys.executable, script, "rules-upgrade", repo],
                capture_output=True,
                text=True,
                check=False,
            )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("'1.0.0/ot/hotfix' uses a name reserved for HOTFIX", res.stderr)


if __name__ == "__main__":
    unittest.main()
