"""Unit tests for the `qs-fixture` attribute (deliberately broken fixtures).

python3 -m unittest discover -s tests/unit -v
"""

import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import generated  # noqa: E402


class FixtureAttributeTest(unittest.TestCase):
    """Checks generated.skip_reason and is_fixture against a throwaway repository."""

    def setUp(self):
        """Clear the per-run cache so temporary repositories do not leak results."""
        generated.clear_cache()

    def _repo(self, attrs):
        """Create a temporary repository with the given .gitattributes text and return its path."""
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        subprocess.run(["git", "init", "-q", d.name], check=True)
        with open(os.path.join(d.name, ".gitattributes"), "w", encoding="utf-8") as fh:
            fh.write(attrs)
        return d.name

    def test_set_is_fixture(self):
        """A file with qs-fixture is skipped and listed as fixture."""
        d = self._repo("bad/** qs-fixture\n")
        self.assertTrue(generated.is_fixture(d, "bad/x.py"))
        self.assertTrue(generated.is_generated(d, "bad/x.py"))
        self.assertEqual(generated.skip_reason(d, "bad/x.py"), "fixture")

    def test_unset_is_not_skipped(self):
        """A file without the attribute is checked normally."""
        d = self._repo("bad/** qs-fixture\n")
        self.assertFalse(generated.is_fixture(d, "good/x.py"))
        self.assertIsNone(generated.skip_reason(d, "good/x.py"))

    def test_negated_wins(self):
        """-qs-fixture on a later line wins over the broader pattern."""
        d = self._repo("bad/** qs-fixture\nbad/keep.py -qs-fixture\n")
        self.assertIsNone(generated.skip_reason(d, "bad/keep.py"))
        self.assertEqual(generated.skip_reason(d, "bad/other.py"), "fixture")

    def test_generated_reason(self):
        """qs-generated alone is listed as generated."""
        d = self._repo("g.json qs-generated\n")
        self.assertEqual(generated.skip_reason(d, "g.json"), "generated")

    def test_file_fallback(self):
        """Without git the root .gitattributes answers the same way."""
        d = self._repo("bad/** qs-fixture\nbad/keep.py -qs-fixture\n")
        self.assertTrue(generated._file_says(d, "bad/x.py", generated.FIXTURE))
        self.assertFalse(generated._file_says(d, "bad/keep.py", generated.FIXTURE))


if __name__ == "__main__":
    unittest.main()
