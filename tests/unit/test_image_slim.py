"""Unit test: the installer keeps the image small (one pip, no headers, maps or npm cache).

python3 -m unittest discover -s tests/unit -v
"""

import importlib.machinery
import importlib.util
import os
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_installer():
    """Import install/qs-install, which has no .py extension, as a module.

    Returns:
        The loaded module.

    Raises:
        OSError: when the file cannot be read.
    """
    loader = importlib.machinery.SourceFileLoader(
        "qs_install", os.path.join(ROOT, "install", "qs-install")
    )
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("qs_install", loader))
    loader.exec_module(module)
    return module


def touch(*parts):
    """Create an empty file and its folders.

    Args:
        *parts: path components of the file.

    Returns:
        The path of the file.
    """
    path = os.path.join(*parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8"):
        pass
    return path


class SharedPipTest(unittest.TestCase):
    """Tool venvs carry no pip; one shared pip installs into them."""

    def test_venv_without_pip_and_shared_install(self):
        """A new tool venv is created without pip and filled by the shared one."""
        qsi = load_installer()
        calls = []
        with tempfile.TemporaryDirectory() as tmp:
            qsi.VENV, qsi.PIP, qsi.DRY = os.path.join(tmp, "venv"), os.path.join(tmp, "pip"), True
            with mock.patch.object(qsi, "sh", lambda cmd, env, shell=False: calls.append(cmd)):
                qsi.do_pip({"pip": {"pkg": "ruff==1.0", "bins": ["ruff"]}}, {})
        venv = os.path.join(tmp, "venv", "ruff")
        self.assertEqual(calls[0], ["python3", "-m", "venv", "--without-pip", venv])
        self.assertEqual(calls[1], ["python3", "-m", "venv", os.path.join(tmp, "pip")])
        self.assertEqual(
            calls[2][:4],
            [
                os.path.join(tmp, "pip", "bin", "pip"),
                "--python",
                os.path.join(venv, "bin", "python"),
                "install",
            ],
        )
        self.assertIn("ruff==1.0", calls[2])


class TrimTest(unittest.TestCase):
    """What nothing reads is removed after an install."""

    def test_trim(self):
        """Headers, source maps and the npm cache go; other files stay."""
        qsi = load_installer()
        with tempfile.TemporaryDirectory() as tmp:
            qsi.NODE, qsi.NPM = os.path.join(tmp, "node"), os.path.join(tmp, "npm")
            qsi.NPM_CACHE = os.path.join(tmp, "cache")
            gone = [
                touch(qsi.NODE, "include", "node", "node.h"),
                touch(qsi.NPM_CACHE, "a"),
                touch(qsi.NPM, "node_modules", "p", "i.js.map"),
                touch(qsi.NODE, "lib", "x.mjs.map"),
            ]
            kept = [
                touch(qsi.NPM, "node_modules", "p", "i.js"),
                touch(qsi.NPM, "node_modules", "p", "keys.map"),
            ]
            qsi.trim()
            self.assertEqual([p for p in gone if os.path.exists(p)], [])
            self.assertEqual([p for p in kept if not os.path.exists(p)], [])

    def test_npm_cache_is_the_removed_one(self):
        """npm is told to write its cache in the folder that trim() removes."""
        qsi = load_installer()
        self.assertEqual(qsi.env_with_runtimes({"runtimes": {}})["NPM_CONFIG_CACHE"], qsi.NPM_CACHE)


if __name__ == "__main__":
    unittest.main()
