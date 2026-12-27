"""Tests of the pinned checksums: helpers, installer, generator check and pin-checksums."""

import contextlib
import hashlib
import importlib
import importlib.util
import io
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
gen = importlib.import_module("gen")

GOOD = "a" * 64
ARM = "b" * 64


def load_pin():
    """Import tools/pin-checksums.py, whose name is not a Python identifier."""
    spec = importlib.util.spec_from_file_location("pin", ROOT / "tools" / "pin-checksums.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def catalog(spec):
    """Return a one-tool table with the given install spec."""
    return {"demo": {"install": [spec]}}


class HelperTest(unittest.TestCase):
    """url(), jar() and phar() accept sha256 and the installer reads it per architecture."""

    def test_helpers_keep_the_checksum(self):
        """One value or one per architecture reaches the install spec."""
        both = {"amd64": GOOD, "arm64": ARM}
        spec = gen.core.url("https://x/{arch}.zip", ["x"], sha256=both)
        self.assertEqual(gen.installer.source(spec, "arm64"), ("https://x/aarch64.zip", ARM))
        for helper in (gen.core.jar, gen.core.phar):
            with self.subTest(helper=helper.__name__):
                spec = helper("https://x/y", "y", sha256=GOOD)
                self.assertEqual(gen.installer.source(spec, "amd64"), ("https://x/y", GOOD))


class GeneratorTest(unittest.TestCase):
    """gen.py refuses a direct download without a checksum."""

    def test_catalog_is_complete(self):
        """Every download of the real catalog has its value."""
        self.assertEqual(gen.check_checksums(gen.core.TOOLS, gen.core.RUNTIMES), [])

    def test_missing_checksum_fails(self):
        """A missing, short or missing-for-one-architecture value is an error."""
        for spec in (
            gen.core.jar("https://x/y.jar", "y"),
            gen.core.phar("https://x/y.phar", "y", sha256="abc"),
            gen.core.url("https://x/{arch}", ["x"], sha256={"amd64": GOOD}),
        ):
            with self.subTest(spec=spec):
                self.assertEqual(len(gen.check_checksums(catalog(spec), {})), 1)

    def test_one_value_for_two_files_fails(self):
        """A single string cannot cover files that differ by architecture."""
        spec = gen.core.gh("o/r", "v1", "r-{arch}", ["r"], sha256=GOOD)
        self.assertIn("per architecture", gen.check_checksums(catalog(spec), {})[0])

    def test_check_mode_exits_with_error(self):
        """gen.py --check returns 1 when the catalog lacks a checksum."""
        spec = gen.core.jar("https://x/y.jar", "y")
        out = io.StringIO()
        with (
            mock.patch.dict(gen.core.RUNTIMES, {"demo": {"install": [spec]}}),
            contextlib.redirect_stdout(out),
        ):
            self.assertEqual(gen.main(["--check"]), 1)
        self.assertIn("no valid sha256 for https://x/y.jar", out.getvalue())


class InstallerTest(unittest.TestCase):
    """A file that does not match its checksum is not installed."""

    def setUp(self):
        """Serve a small file from a temporary folder and install into it."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.file = self.tmp / "tool.jar"
        self.file.write_bytes(b"payload")
        self.pkg = self.tmp / "pkg"
        patch = mock.patch.object(gen.installer, "PKG", str(self.pkg))
        patch.start()
        self.addCleanup(patch.stop)

    def test_mismatch_stops_every_channel(self):
        """url, jar and phar raise with both values and link nothing."""
        address = self.file.as_uri()
        specs = (
            gen.core.url(address, ["tool.jar"], arch=None, sha256=GOOD),
            gen.core.jar(address, "tool", sha256=GOOD),
            gen.core.phar(address, "tool", sha256=GOOD),
        )
        got = hashlib.sha256(b"payload").hexdigest()
        for spec in specs:
            with (
                self.subTest(spec=spec),
                mock.patch.object(gen.installer, "wrapper") as wrapper,
                self.assertRaises(RuntimeError) as error,
            ):
                gen.installer.run_specs("tool", "demo", [spec], {}, "amd64", set())
            wrapper.assert_not_called()
            text = str(error.exception)
            for part in ("checksum mismatch", address, GOOD, got, "not installed"):
                self.assertIn(part, text)
        self.assertEqual([p for p in self.pkg.rglob("*") if p.is_file()], [])


class PinTest(unittest.TestCase):
    """pin-checksums picks the publisher value, else two downloads, and rewrites sources."""

    def setUp(self):
        """Load a fresh copy of the tool."""
        self.pin = load_pin()

    def test_publisher_value_wins(self):
        """The release digest is used without downloading the file."""
        url = "https://github.com/o/r/releases/download/v1/a%2Bb"
        with (
            mock.patch.object(self.pin, "release_digests", return_value={"a+b": GOOD}),
            mock.patch.object(self.pin, "hashed") as hashed,
        ):
            self.assertEqual(self.pin.checksum(url), (GOOD, "publisher"))
        hashed.assert_not_called()

    def test_computed_needs_two_equal_downloads(self):
        """Without a publisher value two downloads must agree."""
        with mock.patch.object(self.pin, "published", return_value=None):
            with mock.patch.object(self.pin, "hashed", side_effect=[GOOD, GOOD]):
                self.assertEqual(self.pin.checksum("u"), (GOOD, "computed"))
            with (
                mock.patch.object(self.pin, "hashed", side_effect=[GOOD, ARM]),
                self.assertRaises(RuntimeError),
            ):
                self.pin.checksum("u")

    def test_rewrite_replaces_changed_values(self):
        """--write swaps the old literal in the catalog sources."""
        with tempfile.TemporaryDirectory() as tmp:
            source = os.path.join(tmp, "registry", "src", "fam.py")
            os.makedirs(os.path.dirname(source))
            Path(source).write_bytes(f'sha256="{GOOD}"\n'.encode())
            with mock.patch.object(self.pin.gen, "ROOT", tmp):
                self.assertEqual(len(self.pin.rewrite({GOOD: ARM})), 1)
            self.assertEqual(Path(source).read_bytes(), f'sha256="{ARM}"\n'.encode())


class PinnedVersionTest(unittest.TestCase):
    """No install script asks for a floating version."""

    def test_no_floating_versions(self):
        """Version ranges and wildcards are not used in install scripts."""
        entries = [*gen.core.TOOLS.values(), *gen.core.RUNTIMES.values()]
        scripts = [s["script"] for e in entries for s in e.get("install", []) if "script" in s]
        for text in scripts:
            self.assertNotRegex(text, r"~>|--version '?[0-9.]*\*")


if __name__ == "__main__":
    unittest.main()
