"""Unit tests of the gateway model catalogue: order, data classes and generated files.

python3 -m unittest discover -s tests/unit -v
"""

import contextlib
import importlib.util
import io
import json
import os
import shutil
import tempfile
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = importlib.util.spec_from_file_location(
    "ai_models", os.path.join(ROOT, "scripts", "ai-models.py")
)
assert SPEC
assert SPEC.loader
ai = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ai)

TEXT = ai.read(os.path.join(ROOT, ai.CATALOG))


def row(name):
    """The table line of a model.

    Args:
        name: model name in the catalogue.

    Returns:
        str: the line.
    """
    return TEXT.split("\n")[ai.parse(TEXT)["lines"][name]]


def changed(name, **cells):
    """The catalogue with some cells of one model replaced.

    Args:
        name: model name.
        **cells: column -> new value.

    Returns:
        str: the new catalogue text.
    """
    model = next(m for m in ai.parse(TEXT)["models"] if m["name"] == name)
    model.update(cells)
    return TEXT.replace(row(name), ai.row_line(model, ai.MODEL_KEYS))


def loaded(text, name):
    """One generated file as data.

    Args:
        text: catalogue text.
        name: generated file name.

    Returns:
        dict: the parsed YAML.
    """
    return yaml.safe_load(ai.generate(ai.parse(text))[name])


def reachable(text, name, role):
    """Every provider model that a role of a generated file can reach.

    Args:
        text: catalogue text.
        name: config.yaml or demo.yaml.
        role: role name.

    Returns:
        list[str]: LiteLLM model ids, the first choice first.
    """
    doc = loaded(text, name)
    known = {
        m["model_name"]: m["litellm_params"]["model"]
        for m in loaded(text, "providers.yaml")["model_list"]
    }
    first = next(m for m in doc["model_list"] if m["model_name"] == role)
    rest = {}
    for item in doc["router_settings"].get("fallbacks", []):
        rest.update(item)
    return [first["litellm_params"]["model"]] + [known[n] for n in rest.get(role, [])]


class CatalogTest(unittest.TestCase):
    """Order, data classes and the generated gateway files."""

    def test_committed_files_are_fresh(self):
        """The yaml files of the repository match the catalogue."""
        self.assertEqual(ai.stale(ROOT, ai.parse(TEXT)), [])

    def test_line_order_is_preference(self):
        """Moving a line up makes that model the first of its roles."""
        lines = TEXT.split("\n")
        index = ai.parse(TEXT)["lines"]
        lines.insert(index["gemini-flash"], lines.pop(index["groq-gpt-oss"]))
        first = reachable("\n".join(lines), "config.yaml", "role-intern")[0]
        self.assertEqual(first, "groq/openai/gpt-oss-120b")

    def test_private_roles_stay_local(self):
        """With paid models off, no internal or regulated role reaches a remote endpoint."""
        for name, role in (
            ("config.yaml", "role-lead"),
            ("config.yaml", "role-dev"),
            ("config.yaml", "role-review"),
            ("config.yaml", "role-local"),
            ("demo.yaml", "role-local"),
        ):
            for model in reachable(TEXT, name, role):
                self.assertTrue(model.startswith("ollama_chat/"), (name, role, model))

    def test_paid_models_are_off(self):
        """Off models are not in the gateway."""
        names = [m["model_name"] for m in loaded(TEXT, "providers.yaml")["model_list"]]
        for name in ("claude-opus", "deepseek-flash", "deepseek/*", "anthropic/*"):
            self.assertNotIn(name, names)

    def test_bytez(self):
        """Bytez is reached through its OpenAI endpoint, with its own key variable."""
        models = loaded(TEXT, "providers.yaml")["model_list"]
        params = next(m for m in models if m["model_name"] == "bytez-qwen")["litellm_params"]
        self.assertEqual(params["api_base"], "https://api.bytez.com/models/v2/openai/v1")
        self.assertEqual(params["api_key"], "os.environ/BYTEZ_API_KEY")

    def test_no_stale_ids(self):
        """Identifiers that the providers retired are gone."""
        text = "".join(ai.generate(ai.parse(TEXT)).values())
        for old in ("claude-opus-5-5", "nvidia_nim/openai/gpt-oss-120b", "llama-3.1-8b-instant"):
            self.assertNotIn(old, text)

    def test_public_only_providers(self):
        """Free tiers, Bytez, NVIDIA NIM and DeepSeek cannot be given a higher class."""
        for name in ("gemini-flash", "bytez-qwen", "nvidia-kimi", "deepseek-flash"):
            for data in ("internal", "regulated"):
                with self.assertRaises(ai.CatalogError):
                    ai.parse(changed(name, data=data))

    def test_remote_model_is_not_local(self):
        """Only Ollama counts as local, and role-local takes nothing else."""
        with self.assertRaises(ai.CatalogError):
            ai.parse(changed("gemini-flash", tier="local"))
        with self.assertRaises(ai.CatalogError):
            ai.parse(changed("claude-opus", roles="local"))

    def test_chain_that_breaks_the_class(self):
        """A public model in a private role is refused, also as a fallback or while off."""
        for name in ("gemini-flash", "deepseek-flash"):
            with self.assertRaisesRegex(ai.CatalogError, "role-dev takes internal"):
                ai.parse(changed(name, roles="dev"))

    def test_no_class_means_public(self):
        """An empty data cell is public: enough for public roles only."""
        self.assertEqual(
            next(
                m
                for m in ai.parse(changed("claude-haiku", roles="intern", data=""))["models"]
                if m["name"] == "claude-haiku"
            )["data"],
            "public",
        )
        with self.assertRaises(ai.CatalogError):
            ai.parse(changed("claude-opus", data=""))

    def test_unsafe_id(self):
        """An id that would change the YAML structure is refused."""
        with self.assertRaises(ai.CatalogError):
            ai.parse(changed("gemini-flash", model="x, api_base: y"))


class CommandTest(unittest.TestCase):
    """The use and claude commands, on a copy of the catalogue."""

    def setUp(self):
        """Copy ai-stack to a temporary root."""
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = self.tmp.name
        shutil.copytree(os.path.join(ROOT, "ai-stack", "litellm"), self.path(ai.OUTPUT))
        shutil.copy(os.path.join(ROOT, ai.CATALOG), self.path(ai.CATALOG))
        self.settings = self.path(".claude", "settings.local.json")

    def path(self, *parts):
        """Path under the temporary root.

        Args:
            *parts: path segments.

        Returns:
            str: the path.
        """
        return os.path.join(self.root, *parts)

    def run_command(self, *argv):
        """Run a command of the script.

        Args:
            *argv: its arguments.

        Returns:
            tuple[int, str]: exit code and everything printed.
        """
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = ai.main(list(argv), root=self.root)
        return code, out.getvalue()

    def claude(self, *argv):
        """Run `claude` for the temporary project.

        Args:
            *argv: arguments after 'claude'.

        Returns:
            tuple[int, str]: exit code and everything printed.
        """
        return self.run_command("claude", *argv, "--project", self.root)

    def test_use_pins_a_provider(self):
        """`use` changes the first model of a role and regenerates; '-' undoes it."""
        self.assertEqual(self.run_command("use", "role-long", "groq-gpt-oss")[0], 0)
        text = ai.read(self.path(ai.CATALOG))
        self.assertEqual(reachable(text, "config.yaml", "role-long")[0], "groq/openai/gpt-oss-120b")
        self.assertEqual(self.run_command("check")[0], 0)
        self.assertEqual(self.run_command("use", "role-long", "-")[0], 0)
        text = ai.read(self.path(ai.CATALOG))
        self.assertEqual(reachable(text, "config.yaml", "role-long")[0], "gemini/gemini-3.8-flash")

    def test_use_refusals(self):
        """A lower class, an off model or an unknown one changes nothing."""
        for role, model in (
            ("role-dev", "gemini-flash"),
            ("role-local", "groq-gpt-oss"),
            ("role-dev", "claude-sonnet"),
            ("role-long", "nope"),
        ):
            self.assertEqual(self.run_command("use", role, model)[0], 1, (role, model))
        self.assertEqual(ai.read(self.path(ai.CATALOG)), TEXT)

    def test_list_shows_no_key(self):
        """`list` prints the models and no variable or key."""
        code, out = self.run_command("list")
        self.assertEqual(code, 0)
        self.assertIn("bytez-qwen", out)
        self.assertNotIn("API_KEY", out)

    def test_claude_prints_by_default(self):
        """Without --write nothing is written; the class of the project picks the roles."""
        code, out = self.claude("on", "--data", "regulated")
        self.assertEqual(code, 0)
        self.assertIn('"ANTHROPIC_DEFAULT_HAIKU_MODEL": "role-local"', out)
        self.assertFalse(os.path.exists(self.settings))
        self.assertEqual(self.claude("on")[0], 1)
        env = ai.claude_env(ai.parse(TEXT), "internal", False)
        self.assertEqual(env["ANTHROPIC_DEFAULT_HAIKU_MODEL"], "role-dev")
        env = ai.claude_env(ai.parse(TEXT), "internal", True)
        self.assertEqual(set(env.values()) - {ai.GATEWAY}, {"role-local"})

    def test_claude_write_keeps_other_settings(self):
        """`on` and `off` merge into the project file and never print its values."""
        os.makedirs(os.path.dirname(self.settings))
        ai.write(self.settings, json.dumps({"env": {"SECRET": "hush"}, "model": "opus"}))
        code, out = self.claude("on", "--data", "public", "--write")
        self.assertEqual(code, 0)
        self.assertNotIn("hush", out)
        saved = json.loads(ai.read(self.settings))
        self.assertEqual(saved["env"]["ANTHROPIC_DEFAULT_SONNET_MODEL"], "role-dev")
        self.assertNotIn("ANTHROPIC_AUTH_TOKEN", saved["env"])
        self.assertEqual(self.claude("off", "--write")[0], 0)
        self.assertEqual(
            json.loads(ai.read(self.settings)), {"env": {"SECRET": "hush"}, "model": "opus"}
        )

    def test_claude_leaves_a_foreign_gateway(self):
        """A gateway set by someone else is not overwritten."""
        os.makedirs(os.path.dirname(self.settings))
        other = json.dumps({"env": {"ANTHROPIC_BASE_URL": "https://example.test"}})
        ai.write(self.settings, other)
        self.assertEqual(self.claude("on", "--data", "public", "--write")[0], 1)
        self.assertEqual(ai.read(self.settings), other)


if __name__ == "__main__":
    unittest.main()
