"""Static checks of .github/workflows/image.yml (GJ6). Never calls a registry."""

import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATH = os.path.join(ROOT, ".github", "workflows", "image.yml")


def _text():
    """Return the workflow text.

    Returns:
        The content of image.yml.
    Raises:
        OSError: when the file is missing.
    """
    with open(PATH, encoding="utf-8") as handle:
        return handle.read()


class ImageWorkflow(unittest.TestCase):
    """Checks the contract of the image workflow."""

    def test_trigger_release_tags_only(self):
        """The workflow runs on release tags and nothing else."""
        text = _text()
        self.assertRegex(text, r'(?m)^on:\n  push:\n    tags:\n      - "\[0-9\]')
        self.assertNotIn("branches:", text)
        self.assertNotIn("pull_request", text)

    def test_packages_write_on_job_only(self):
        """Top-level permissions are read-only; packages: write lives in the job."""
        text = _text()
        self.assertRegex(text, r"(?m)^permissions:\n  contents: read\n")
        self.assertEqual(text.count("packages: write"), 1)
        self.assertGreater(text.index("packages: write"), text.index("\njobs:"))

    def test_lowercase_owner_and_name(self):
        """The image is ghcr.io/<lower owner>/code-quality-suite:<tag>."""
        text = _text()
        self.assertIn("tr '[:upper:]' '[:lower:]'", text)
        self.assertIn('name="ghcr.io/$owner/code-quality-suite"', text)
        self.assertIn('tags="$name:$TAG"', text)

    def test_latest_only_for_non_prerelease(self):
        """latest is added only when the tag has no pre-release suffix."""
        text = _text()
        self.assertRegex(text, r"\*-\*\) ;;\n\s+\*\) tags=\"\$tags,\$name:latest\" ;;")

    def test_refuses_existing_tag(self):
        """An existing image tag fails the job before pushing."""
        text = _text()
        self.assertIn("imagetools inspect", text)
        self.assertLess(text.index("imagetools inspect"), text.index("push: true"))
        self.assertIn("exit 1", text)

    def test_oci_labels(self):
        """The image carries the OCI source, revision and version labels."""
        text = _text()
        for key in ("source", "revision", "version"):
            self.assertIn(f"org.opencontainers.image.{key}=", text)

    def test_actions_pinned_and_timeout(self):
        """Every action is pinned to a 40-char SHA and the job has a timeout."""
        text = _text()
        uses = re.findall(r"(?m)^\s+- uses: (\S+)", text)
        self.assertTrue(uses)
        for ref in uses:
            self.assertRegex(ref, r"@[0-9a-f]{40}$")
        self.assertIn("timeout-minutes:", text)
        self.assertNotIn("secrets.", text)


if __name__ == "__main__":
    unittest.main()
