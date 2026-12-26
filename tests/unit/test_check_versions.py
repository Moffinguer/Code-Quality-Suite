"""Unit tests for tools/check-versions.py, with the registries and git stubbed.

python3 -m unittest tests.unit.test_check_versions -v
"""

import contextlib
import importlib.util
import io
import json
import os
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = importlib.util.spec_from_file_location(
    "check_versions", os.path.join(ROOT, "tools", "check-versions.py")
)
assert SPEC
assert SPEC.loader
cv = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cv)


def latest(current, tags):
    """Run latest_tag() against a fixed tag list.

    Args:
        current: pinned tag.
        tags: tag names the repository publishes.
    Returns:
        What latest_tag() picks.
    """
    with mock.patch.object(cv, "gh_tags", return_value=tags):
        return cv.latest_tag("o/r", current)


class TagSchemes(unittest.TestCase):
    """latest_tag() on the tag schemes of the catalogue."""

    def test_more_or_fewer_parts(self):
        """A newer release with one part less or more is seen (agda)."""
        tags = ["v2.8.0.2", "v2.9.0", "v2.9.0-rc1"]
        self.assertEqual(latest("v2.8.0.2", tags), "v2.9.0")
        self.assertEqual(latest("v3.10", ["v3.10", "v3.10.1"]), "v3.10.1")

    def test_dated_and_counted_tags(self):
        """Month tags (ols) and commit-count tags (verible) are compared."""
        months = ["dev-2025-12", "dev-2026-08", "dev-2026-12", "nightly"]
        self.assertEqual(latest("dev-2026-08", months), "dev-2026-12")
        builds = ["v0.0-437-ga6d3664", "v0.0-4296-g0f262651", "v0.0-4318-g18044dc8"]
        self.assertEqual(latest("v0.0-4296-g0f262651", builds), "v0.0-4318-g18044dc8")

    def test_year_is_another_scheme(self):
        """Old year and build-number tags are not newer than versions (plantuml)."""
        tags = ["v8059", "v2017.11", "v1.2026.8", "v1.2026.10"]
        self.assertEqual(latest("v1.2026.8", tags), "v1.2026.10")

    def test_build_variant(self):
        """An -otpNN pin sees plain releases and stays put on a tie."""
        tags = ["4.1.1", "4.1.1-otp24"]
        self.assertEqual(latest("4.1.1-otp24", tags), "4.1.1-otp24")
        self.assertEqual(latest("4.1.1-otp24", [*tags, "6.0.1"]), "6.0.1")


class Scripts(unittest.TestCase):
    """script_items() on the kinds of install script."""

    def found(self, script):
        """Return (channel, name, current) of each download of a script.

        Args:
            script: install script text.
        Returns:
            A list of triples.
        """
        return [item[1:4] for item in cv.script_items("t", script)]

    def test_package_commands(self):
        """gem, dotnet tool and go install give name and version."""
        self.assertEqual(
            self.found("GEM_HOME=/g gem install --no-document rubocop -v '~> 1.80' && ln -s a b"),
            [("gem", "rubocop", "~> 1.80")],
        )
        self.assertEqual(
            self.found("gem install --no-document -i /opt/gems haml_lint -v 0.78.0"),
            [("gem", "haml_lint", "0.78.0")],
        )
        self.assertEqual(
            self.found("dotnet tool install fantomas --tool-path /opt/d --version '7.*'"),
            [("nuget", "fantomas", "7.*")],
        )
        self.assertEqual(
            self.found("/go/bin/go install github.com/hashicorp/hcl/v2/cmd/hclfmt@v2.25.0"),
            [("go", "hashicorp/hcl", "v2.25.0")],
        )

    def test_downloads(self):
        """Release assets and tagged clones are found, both in one script."""
        script = (
            "curl -o r https://github.com/erlang/rebar3/releases/download/3.24.0/rebar3\n"
            'git clone -q --depth 1 --branch v1.3.0 https://github.com/o/fmt "$t/s" && make'
        )
        self.assertEqual(
            self.found(script),
            [("script", "o/fmt", "v1.3.0"), ("script", "erlang/rebar3", "3.24.0")],
        )

    def test_unpinned_and_unknown(self):
        """Floating, commit-pinned and unrecognised downloads are all listed."""
        self.assertEqual(
            self.found("julia -e 'using Pkg; Pkg.add(\"JuliaFormatter\")'"),
            [("julia", "JuliaFormatter", "floating")],
        )
        sha = "a" * 40
        script = f"git clone https://github.com/o/r d && git -C d checkout {sha}"
        self.assertEqual(self.found(script), [("script", "o/r", sha)])
        self.assertEqual(
            self.found("curl -fsSL https://example.org/x.tgz | tar x"),
            [("script", "t: unrecognised download", "-")],
        )
        self.assertEqual(self.found("install -m 0644 a b"), [])


class Items(unittest.TestCase):
    """items() on what script and apt installs add."""

    def test_apt_only_tools_are_listed(self):
        """An apt tool is listed; an apt helper of a script install is not."""
        reg = {
            "tools": {
                "a": {"install": [{"apt": ["nim"]}]},
                "b": {"install": [{"apt": ["zstd"]}, {"script": "gem install x -v 1.0"}]},
            },
            "runtimes": {},
        }
        self.assertEqual(
            [item[:4] for item in cv.items(reg)],
            [("a", "apt", "nim", "ubuntu"), ("b", "gem", "x", "1.0")],
        )


class Status(unittest.TestCase):
    """check() and main() never report as ok what they did not compare."""

    def status(self, channel, name, current, tags=()):
        """Run check() on one item with the lookups stubbed.

        Args:
            channel, name, current: fields of the item.
            tags: tag names git would list.
        Returns:
            The result dict of check().
        """
        with (
            mock.patch.object(cv, "gh_tags", return_value=list(tags)),
            mock.patch.object(cv, "http_json", return_value={"version": "1.93.0"}),
        ):
            return cv.check(("t", channel, name, current, []), False)

    def test_not_checked_has_a_reason(self):
        """No source, a commit pin and an unmatched scheme are "not checked"."""
        for current, tags in (("-", []), ("a" * 40, []), ("v1.0", ["nightly"])):
            result = self.status("script", "o/r", current, tags)
            self.assertEqual(result["status"], "not checked")
            self.assertTrue(result["note"])

    def test_failed_lookup(self):
        """An unreachable source is "not checked" and names the failure."""
        with mock.patch.object(cv, "latest_npm", side_effect=OSError):
            result = cv.check(("t", "npm", "x", "1.0.0", []), False)
        self.assertEqual(result["status"], "not checked")
        self.assertIn("OSError", result["note"])

    def test_floating_and_exact_gem(self):
        """A version range is floating and shows the latest; an exact one is compared."""
        result = self.status("gem", "rubocop", "~> 1.80")
        self.assertEqual((result["status"], result["latest"]), ("floating", "1.93.0"))
        self.assertEqual(self.status("gem", "rubocop", "1.93.0")["status"], "ok")
        self.assertEqual(self.status("gem", "rubocop", "1.80.0")["status"], "update")

    def test_nuget_skips_prereleases(self):
        """NuGet's latest is the highest version without a suffix."""
        with mock.patch.object(
            cv, "http_json", return_value={"versions": ["1.4.3", "2.0.0-beta1"]}
        ):
            self.assertEqual(cv.latest_nuget("CSharpier"), "1.4.3")

    def test_new_asset_names(self):
        """A new version that contains the old one is written once in the asset URL."""
        asked = []
        item = ("t", "github", "o/r", "v1.13.1", ["https://x/v1.13.1/a_1.13.1.gz"])
        with (
            mock.patch.object(cv, "gh_tags", return_value=["v1.13.1", "v1.13.13"]),
            mock.patch.object(cv, "head_ok", side_effect=lambda u: not asked.append(u)),
        ):
            cv.check(item, True)
        self.assertEqual(asked[-1], "https://x/v1.13.13/a_1.13.13.gz")

    def test_json_and_exit_code(self):
        """--json carries the state and main() still returns 0."""
        out = io.StringIO()
        items = [("t", "script", "o/r", "-", [])]
        with mock.patch.object(cv, "items", return_value=items), contextlib.redirect_stdout(out):
            self.assertEqual(cv.main(["--json"]), 0)
        self.assertEqual(json.loads(out.getvalue())[0]["status"], "not checked")


if __name__ == "__main__":
    unittest.main()
