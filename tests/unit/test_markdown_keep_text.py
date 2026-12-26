"""The Markdown fixer never changes visible text: MD037 is reported, not auto-fixed.

The end-to-end tests need node and markdownlint-cli2 (both are in the gate image).

python3 -m unittest discover -s tests/unit -v
"""

import os
import shutil
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "engine"))

import runner  # noqa: E402

import registry  # noqa: E402

REG = registry.Registry(  # type: ignore[attr-defined, unused-ignore]
    os.path.join(ROOT, "registry", "registry.json")
)

# Words ending in an underscore (prose, table, list) and emphasis markers with stray spaces.
KEPT = (
    "# Title\n\n"
    "Prefixes FEAT_ y BUG_ are used.\n\n"
    "| a | b |\n| --- | --- |\n| FEAT_ y BUG_ | x |\n\n"
    "- FEAT_ y BUG_\n\n"
    "Real ** stray ** and _ spaced _ emphasis, 2 * 3 * 4.\n"
)


class MarkdownFixerKeepsText(unittest.TestCase):
    """Guards the MD037 auto-fix of the markdownlint formatter."""

    def test_fixer_preloads_the_guard(self):
        """The fix tool loads a preload that exists in the engine."""
        option = REG.tools["markdownlint-fix"]["env"]["NODE_OPTIONS"]
        path = option.removeprefix("--import=").replace("{suite}", ROOT)
        self.assertTrue(os.path.isfile(path), path)

    def _run(self, tool_id, text, project_config=None):
        """Run a registry Markdown tool in fix mode on a temporary file.

        Args:
            tool_id: the registry tool.
            text: the Markdown source.
            project_config: text of a project .markdownlint.jsonc, or None.

        Returns:
            tuple: (StepResult, file text after the run).
        """
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "t.md")
            with open(path, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(text)
            if project_config:
                with open(os.path.join(d, ".markdownlint.jsonc"), "w", encoding="utf-8") as fh:
                    fh.write(project_config)
            ctx = runner.Ctx(d, "fix", d, {}, set())
            # why: inside the image SUITE is the installed engine, not this checkout
            with mock.patch.object(runner, "SUITE", ROOT):
                res = runner.run_tool(REG.tools[tool_id], {}, None, ctx, ["t.md"], None, "markdown")
            with open(path, encoding="utf-8", newline="") as fh:
                return res, fh.read()

    @unittest.skipUnless(shutil.which("markdownlint-cli2"), "markdownlint-cli2 is not installed")
    def test_text_is_kept_and_still_reported(self):
        """The fixer leaves the text alone, also under a project config; the linter reports it."""
        for config in (None, '{"default": true}\n'):
            res, out = self._run("markdownlint-fix", KEPT, config)
            self.assertEqual(out, KEPT, res.output)
        res, _ = self._run("markdownlint", KEPT)
        self.assertEqual(res.status, {"t.md": "ERROR"})
        self.assertIn("MD037", "\n".join(res.output))

    @unittest.skipUnless(shutil.which("markdownlint-cli2"), "markdownlint-cli2 is not installed")
    def test_other_fixes_still_apply(self):
        """Only MD037 is guarded: trailing spaces are still removed."""
        res, out = self._run("markdownlint-fix", "# Title\n\nText   \n")
        self.assertEqual(out, "# Title\n\nText\n", res.output)


if __name__ == "__main__":
    unittest.main()
