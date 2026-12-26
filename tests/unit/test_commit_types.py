"""The commit types `deps` and `security`: defaults, project lists, changelog and version step."""

import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import changelog  # noqa: E402
import policy  # noqa: E402
import semver  # noqa: E402

NEW_TYPES = ("deps", "security")


class DefaultTypesTest(unittest.TestCase):
    """The new types are allowed by default, and a project list stays as written."""

    def test_on_by_default(self):
        """A rules file without commit.types allows both, and so does MIGRATION."""
        exported = policy.shell_env({})
        for typ in NEW_TYPES:
            self.assertIn(typ, policy.get({}, "commit")["types"])
            self.assertIn(typ, policy.DEFAULTS["branches"]["special"]["MIGRATION"]["types"])
        self.assertIn("revert|deps|security'", exported)

    def test_own_list_is_kept(self):
        """Neither the effective policy nor an upgrade adds types to a project list."""
        data = {"commit": {"types": ["feat", "fix"]}}
        self.assertEqual(policy.get(data, "commit")["types"], ["feat", "fix"])
        policy.upgrade(data)
        self.assertEqual(data["commit"]["types"], ["feat", "fix"])


class ChangelogTypesTest(unittest.TestCase):
    """Sections and version step of the new types."""

    def test_sections(self):
        """security has its own section, deps goes with the changes; older forms do not move."""
        self.assertEqual(changelog.classify("security: fix a leak")[0], "Security")
        self.assertEqual(changelog.classify("security(api): remove md5")[0], "Security")
        self.assertEqual(changelog.classify("deps: update requests")[0], "Changed")
        self.assertEqual(changelog.classify("build(deps): bump x")[0], "Changed")
        self.assertIsNone(changelog.classify("chore(deps): bump x")[0])
        self.assertEqual(changelog.classify("fix(security): close it")[0], "Fixed")

    def test_security_section_is_first_and_valid(self):
        """The rendered entry puts Security first and passes the validator."""
        items = [
            {"group": g, "breaking": False, "text": g, "ref": "aaaaaaa", "ot": "git", "order": n}
            for n, g in enumerate(("Fixed", "Changed", "Security"))
        ]
        block = changelog.render("1.0.1", "2026-12-26", items)
        self.assertLess(block.index("### Security"), block.index("### Changed"))
        self.assertEqual(changelog.validate("# Changelog\n\n" + block)[0], [])

    def test_union_keeps_the_security_section(self):
        """Joining release sections does not drop the security lines."""
        sec = "### Security\n\n- Fix a leak (aaaaaaa; git)\n"
        self.assertIn(sec, changelog.union("1.0.1", "2026-12-26", [sec]))

    def test_patch_step_is_enough(self):
        """A patch release with only these types raises no semver warning."""
        self.assertIsNone(semver.needed_bump("1.0.0", "1.0.1", False, False))


if __name__ == "__main__":
    unittest.main()
