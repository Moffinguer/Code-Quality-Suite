#!/usr/bin/env python3
"""Model catalogue of the gateway: list it, generate the LiteLLM files and switch providers.

  ai-models.py list [--role <role>] [--demo]     the models, or the chain of one role
  ai-models.py use <role> <model|-> [--demo]     pin the first model of a role ('-' unpins)
  ai-models.py generate | check                  write (or verify) ai-stack/litellm/*.yaml
  ai-models.py claude on --data <class> [--demo] [--write] [--project <dir>]
  ai-models.py claude off [--write] [--project <dir>]

The catalogue is ai-stack/models.md. No key is ever read from .env, printed or stored: the generated
files hold variable names only.
"""

import argparse
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join("ai-stack", "models.md")
OUTPUT = os.path.join("ai-stack", "litellm")
GATEWAY = "http://localhost:4000"
CLASSES = ("public", "internal", "regulated")
TIERS = ("local", "paid", "free")
# why: names and ids go unquoted into YAML
SAFE = re.compile(r"[\w*][\w.:/*-]*")
PUBLIC_ONLY = ("bytez", "nvidia_nim", "deepseek")
MODEL_KEYS = (
    "name",
    "provider",
    "model",
    "context",
    "price",
    "tier",
    "data",
    "on",
    "roles",
    "demo",
)
ROLE_KEYS = ("role", "data", "demo data", "first", "demo first")

# why: provider -> (LiteLLM prefix, key variable, fixed endpoint); Bytez and the free pool speak the
# OpenAI protocol, so they share a prefix and differ in the endpoint
PROVIDERS = {
    "anthropic": ("anthropic", "ANTHROPIC_API_KEY", None),
    "bytez": ("openai", "BYTEZ_API_KEY", "https://api.bytez.com/models/v2/openai/v1"),
    "cerebras": ("cerebras", "CEREBRAS_API_KEY", None),
    "cloudflare": ("cloudflare", "CLOUDFLARE_API_KEY", None),
    "codestral": ("codestral", "CODESTRAL_API_KEY", None),
    "cohere_chat": ("cohere_chat", "COHERE_API_KEY", None),
    "deepseek": ("deepseek", "DEEPSEEK_API_KEY", None),
    "freellmapi": ("openai", "FREELLMAPI_KEY", "http://freellmapi:3001/v1"),
    "gemini": ("gemini", "GEMINI_API_KEY", None),
    "github": ("github", "GITHUB_API_KEY", "https://models.github.ai/inference"),
    "groq": ("groq", "GROQ_API_KEY", None),
    "huggingface": ("huggingface", "HUGGINGFACE_API_KEY", None),
    "mistral": ("mistral", "MISTRAL_API_KEY", None),
    "nvidia_nim": ("nvidia_nim", "NVIDIA_NIM_API_KEY", None),
    "ollama": ("ollama_chat", None, "http://ollama:11434"),
    "openrouter": ("openrouter", "OPENROUTER_API_KEY", None),
    "sambanova": ("sambanova", "SAMBANOVA_API_KEY", None),
}
# why: "<provider>/*" routes try any model by id; only for providers without a paid or fixed setup
NO_WILDCARD = ("anthropic", "bytez", "codestral", "freellmapi", "ollama")

CLAUDE_ALIASES = {
    "ANTHROPIC_MODEL": "role-lead",
    "ANTHROPIC_DEFAULT_FABLE_MODEL": "role-lead",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "role-lead",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "role-dev",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "role-intern",
}

HEADER = (
    "# Generated from ai-stack/models.md by scripts/ai-models.py: edit that file, not this one.\n"
)
NOTES = {
    "config.yaml": "# LiteLLM roles for real work. Agents ask for roles, never for a model.\n",
    "demo.yaml": "# Free demo (LITELLM_CONFIG=demo.yaml): PUBLIC DATA ONLY, except role-local.\n",
    "providers.yaml": "# Every model that is on, included by config.yaml and demo.yaml.\n",
}
SETTINGS = """
router_settings:
  # why: a fallback list only holds models that accept the data class of its role
{fallbacks}  num_retries: 1
  timeout: 300
  # why: a free tier that answers 429 is benched for a minute instead of being retried at once
  allowed_fails: 1
  cooldown_time: 60

litellm_settings:
  drop_params: true # why: providers reject parameters they do not know
  turn_off_message_logging: true # why: never store prompt or response bodies in the database

general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
  store_model_in_db: true
"""


class CatalogError(Exception):
    """The catalogue or a request breaks a rule; the message says which one."""


def cells(line):
    """Split one Markdown table line.

    Args:
        line: a line that starts with '|'.

    Returns:
        list[str]: the trimmed cells, '-' turned into ''.
    """
    values = [c.strip() for c in line.strip().strip("|").split("|")]
    return ["" if v == "-" else v for v in values]


def table(lines, keys):
    """Read the table whose header row is `keys`.

    Args:
        lines: the catalogue split into lines.
        keys: the expected column names.

    Returns:
        list[tuple[int, dict]]: (line index, row) for each data row.

    Raises:
        CatalogError: when the table is missing or a row has the wrong number of cells.
    """
    heads = (
        i for i, line in enumerate(lines) if line.startswith("|") and tuple(cells(line)) == keys
    )
    start = next(heads, None)
    if start is None:
        raise CatalogError("no table with the columns: " + ", ".join(keys))
    rows = []
    for index in range(start + 2, len(lines)):
        if not lines[index].startswith("|"):
            break
        values = cells(lines[index])
        if len(values) != len(keys):
            raise CatalogError(f"line {index + 1}: {len(keys)} cells expected")
        rows.append((index, dict(zip(keys, values, strict=True))))
    return rows


def role_names(text):
    """Expand the short role list of a cell.

    Args:
        text: comma separated role names without 'role-'.

    Returns:
        list[str]: the full role names.
    """
    return ["role-" + part.strip() for part in text.split(",") if part.strip()]


def check_model(row):
    """Verify one model row and give it its default class.

    Args:
        row: the model row; 'data' is set to 'public' when empty.

    Raises:
        CatalogError: unknown value, or a class that the provider or tier may not receive.
    """
    name = row["name"]
    row["data"] = row["data"] or "public"
    if not all(SAFE.fullmatch(row[key]) for key in ("name", "model")):
        raise CatalogError(f"{name}: name and model take letters, digits and . : / * -")
    if row["provider"] not in PROVIDERS:
        raise CatalogError(f"{name}: unknown provider {row['provider']}")
    if row["data"] not in CLASSES or row["tier"] not in TIERS or row["on"] not in ("yes", "no"):
        raise CatalogError(f"{name}: wrong value in tier, data or on")
    if (row["tier"] == "local") != (row["provider"] == "ollama"):
        raise CatalogError(f"{name}: tier local and provider ollama go together")
    public_only = row["tier"] == "free" or row["provider"] in PUBLIC_ONLY
    if public_only and row["data"] != "public":
        raise CatalogError(
            f"{name}: free tiers, Bytez, NVIDIA NIM and DeepSeek receive public only"
        )


def chain(catalog, role, demo):
    """Models that answer a role, in order of preference.

    Args:
        catalog: the result of parse().
        role: full role name.
        demo: True for the free configuration.

    Returns:
        list[dict]: the rows that are on, the pinned one first.

    Raises:
        CatalogError: unknown role, a model below the class of the role, a remote model in
            role-local, a pinned model that is not in the chain, or an empty chain.
    """
    column, prefix = ("demo", "demo ") if demo else ("roles", "")
    if role not in catalog["roles"]:
        raise CatalogError(f"unknown role: {role}")
    info = catalog["roles"][role]
    needed = info[prefix + "data"]
    members = [m for m in catalog["models"] if role in role_names(m[column])]
    for model in members:
        if CLASSES.index(model["data"]) < CLASSES.index(needed):
            raise CatalogError(
                f"{role} takes {needed} data and {model['name']} only {model['data']}"
            )
        if role == "role-local" and model["tier"] != "local":
            raise CatalogError(f"role-local takes local models only, not {model['name']}")
    live = [m for m in members if m["on"] == "yes"]
    first = info[prefix + "first"]
    if first and first not in [m["name"] for m in live]:
        raise CatalogError(f"{role}: the pinned model {first} is off or not in the role")
    if not live:
        raise CatalogError(f"{role}: no model is on")
    return sorted(live, key=lambda m: m["name"] != first)


def parse(text):
    """Read and verify the whole catalogue.

    Args:
        text: the content of models.md.

    Returns:
        dict: 'models' (rows in order), 'roles' (name -> row) and 'lines' (name -> line index).

    Raises:
        CatalogError: when any rule is broken.
    """
    lines = text.split("\n")
    models = table(lines, MODEL_KEYS)
    roles = table(lines, ROLE_KEYS)
    catalog = {
        "models": [row for _, row in models],
        "roles": {row["role"]: row for _, row in roles},
        "lines": {row["name"]: index for index, row in models},
        "role_lines": {row["role"]: index for index, row in roles},
    }
    if len(catalog["lines"]) != len(models):
        raise CatalogError("two models have the same name")
    for row in catalog["models"]:
        check_model(row)
        unknown = set(role_names(row["roles"]) + role_names(row["demo"])) - set(catalog["roles"])
        if unknown:
            raise CatalogError(f"{row['name']}: unknown role {sorted(unknown)[0]}")
    for name, info in catalog["roles"].items():
        if info["data"] not in CLASSES or info["demo data"] not in CLASSES:
            raise CatalogError(f"{name}: wrong data class")
        chain(catalog, name, False)
        chain(catalog, name, True)
    return catalog


def entry(name, model):
    """One LiteLLM model_list line.

    Args:
        name: the model_name that callers ask for.
        model: the catalogue row behind it.

    Returns:
        str: the YAML line.
    """
    prefix, key, base = PROVIDERS[model["provider"]]
    out = f"  - model_name: {name}\n    litellm_params:\n      model: {prefix}/{model['model']}\n"
    if base:
        out += f"      api_base: {base}\n"
    if key:
        out += f"      api_key: os.environ/{key}\n"
    return out


def config(catalog, demo):
    """Body of config.yaml or demo.yaml.

    Args:
        catalog: the result of parse().
        demo: True for demo.yaml.

    Returns:
        str: the YAML text after the header comments.
    """
    out = "include:\n  - providers.yaml\n\nmodel_list:\n"
    fallbacks = ""
    for role in catalog["roles"]:
        members = chain(catalog, role, demo)
        out += entry(role, members[0])
        if len(members) > 1:
            fallbacks += f"    - {role}:\n"
            fallbacks += "".join(f"        - {m['name']}\n" for m in members[1:])
    return out + SETTINGS.format(fallbacks="  fallbacks:\n" + fallbacks if fallbacks else "")


def providers(catalog):
    """Body of providers.yaml: the models that are on and the free wildcard routes.

    Args:
        catalog: the result of parse().

    Returns:
        str: the YAML text after the header comments.
    """
    live = [m for m in catalog["models"] if m["on"] == "yes"]
    out = "model_list:\n"
    out += "".join(entry(m["name"], m) for m in live if m["model"] != "*")
    wild = dict.fromkeys(m["provider"] for m in live if m["provider"] not in NO_WILDCARD)
    for provider in wild:
        prefix = PROVIDERS[provider][0]
        out += entry(prefix + "/*", {"provider": provider, "model": "*"})
    return out


def generate(catalog):
    """Content of the three gateway files.

    Args:
        catalog: the result of parse().

    Returns:
        dict[str, str]: file name -> content.
    """
    bodies = {
        "config.yaml": config(catalog, False),
        "demo.yaml": config(catalog, True),
        "providers.yaml": providers(catalog),
    }
    return {name: HEADER + NOTES[name] + body for name, body in bodies.items()}


def read(path):
    """Text of a UTF-8 file, '' when it does not exist.

    Args:
        path: the file.

    Returns:
        str: the content, with '\\n' line ends.
    """
    if not os.path.isfile(path):
        return ""
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def write(path, text):
    """Write a UTF-8 file with '\\n' line ends.

    Args:
        path: the file.
        text: the content.

    Raises:
        OSError: when the file cannot be written.
    """
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def write_gateway(root, catalog):
    """Write the generated files under a suite root.

    Args:
        root: folder that holds ai-stack/.
        catalog: the result of parse().

    Raises:
        OSError: when a file cannot be written.
    """
    for name, text in generate(catalog).items():
        write(os.path.join(root, OUTPUT, name), text)


def stale(root, catalog):
    """Generated files that differ from the catalogue.

    Args:
        root: folder that holds ai-stack/.
        catalog: the result of parse().

    Returns:
        list[str]: the names of the files to regenerate.
    """
    files = generate(catalog).items()
    return [name for name, text in files if read(os.path.join(root, OUTPUT, name)) != text]


def row_line(row, keys):
    """A row written back as a Markdown table line.

    Args:
        row: the row.
        keys: its columns in order.

    Returns:
        str: the line, empty cells as '-'.
    """
    return "| " + " | ".join(row[key] or "-" for key in keys) + " |"


def use(text, role, name, demo):
    """Catalogue text with `name` pinned as the first model of `role`.

    Args:
        text: the current models.md.
        role: full role name.
        name: a model of the table, or '-' to follow the table order again.
        demo: True for the free configuration.

    Returns:
        str: the new text, already verified.

    Raises:
        CatalogError: unknown role or model, model off, or data class too low for the role.
    """
    catalog = parse(text)
    if role not in catalog["roles"]:
        raise CatalogError(f"unknown role: {role}")
    lines = text.split("\n")
    pinned = "" if name == "-" else name
    if pinned:
        if name not in catalog["lines"]:
            raise CatalogError(f"unknown model: {name}")
        model = next(m for m in catalog["models"] if m["name"] == name)
        if model["on"] != "yes":
            raise CatalogError(f"{name} is off: set on = yes in {CATALOG} first")
        column = "demo" if demo else "roles"
        if role not in role_names(model[column]):
            names = [*role_names(model[column]), role]
            model[column] = ", ".join(n[len("role-") :] for n in names)
            lines[catalog["lines"][name]] = row_line(model, MODEL_KEYS)
    info = catalog["roles"][role]
    info["demo first" if demo else "first"] = pinned
    lines[catalog["role_lines"][role]] = row_line(info, ROLE_KEYS)
    result = "\n".join(lines)
    parse(result)
    return result


def listing(catalog, role, demo):
    """Lines of the `list` command.

    Args:
        catalog: the result of parse().
        role: a role to show its chain, or None for every model.
        demo: True for the free configuration.

    Returns:
        list[str]: the printable lines.

    Raises:
        CatalogError: unknown role.
    """
    rows = chain(catalog, role, demo) if role else catalog["models"]
    pattern = "{:<20} {:<12} {:<40} {:>7} {:>10} {:<9} {}"
    keys = ("name", "provider", "model", "context", "price", "data", "on")
    return [pattern.format(*keys)] + [pattern.format(*(m[k] for k in keys)) for m in rows]


def claude_env(catalog, data, demo):
    """Environment that points Claude Code at the gateway without lowering the data class.

    Args:
        catalog: the result of parse().
        data: the data class of the project.
        demo: True when the gateway runs demo.yaml.

    Returns:
        dict[str, str]: variable -> value; no credential.
    """
    column = "demo data" if demo else "data"
    needed = CLASSES.index(data)
    env = {"ANTHROPIC_BASE_URL": GATEWAY}
    for variable, wanted in CLAUDE_ALIASES.items():
        for role in (wanted, "role-dev", "role-local"):
            if CLASSES.index(catalog["roles"][role][column]) >= needed:
                env[variable] = role
                break
    return env


def settings_with(text, env):
    """A Claude Code settings file with the gateway added or removed.

    Args:
        text: the current file, '' when there is none. Its values are kept and never printed.
        env: the variables to set, or None to remove the ones this command sets.

    Returns:
        str: the new JSON text.

    Raises:
        CatalogError: not a JSON object, or a gateway that this command did not set.
    """
    try:
        settings = json.loads(text.lstrip("\ufeff") or "{}")
        block = dict(settings.get("env", {}))
    except (ValueError, AttributeError, TypeError) as error:
        raise CatalogError("the settings file is not a JSON object: not touched") from error
    ours = block.get("ANTHROPIC_DEFAULT_OPUS_MODEL", "").startswith("role-")
    if "ANTHROPIC_BASE_URL" in block and not ours:
        raise CatalogError("the project already uses another gateway: not touched")
    if ours:
        for variable in ("ANTHROPIC_BASE_URL", *CLAUDE_ALIASES):
            block.pop(variable, None)
    block.update(env or {})
    if block:
        settings["env"] = block
    else:
        settings.pop("env", None)
    return json.dumps(settings, indent=2) + "\n"


def claude(catalog, args):
    """The `claude on|off` command: print the project setting, write it only with --write.

    Args:
        catalog: the result of parse().
        args: parsed command line.

    Raises:
        CatalogError: missing --data, or a settings file that must not be touched.
    """
    env = None
    if args.state == "on":
        if not args.data:
            raise CatalogError("say what the project holds: --data public|internal|regulated")
        env = claude_env(catalog, args.data, args.demo)
    path = os.path.join(args.project, ".claude", "settings.local.json")
    if args.write:
        new = settings_with(read(path), env)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        write(path, new)
        print(f"[ai-models] wrote {path}")
        ignored = subprocess.run(
            ["git", "-C", args.project, "check-ignore", "-q", path],
            capture_output=True,
            check=False,
        )
        if ignored.returncode == 1:
            print("[ai-models] add .claude/settings.local.json to .gitignore")
    elif env:
        print(f"Add to {path} (or run again with --write):")
        print(json.dumps({"env": env}, indent=2))
    else:
        print(f"Remove from the env block of {path} (or run again with --write):")
        print(", ".join(("ANTHROPIC_BASE_URL", *CLAUDE_ALIASES)))
    if not env:
        print("Claude Code uses your subscription again.")
        return
    for role in sorted({v for k, v in env.items() if k != "ANTHROPIC_BASE_URL"}):
        names = ", ".join(m["name"] for m in chain(catalog, role, args.demo))
        print(f"{role}: {names}")
    print(
        "Set ANTHROPIC_AUTH_TOKEN (your gateway virtual key) in your shell; it is never written.\n"
        "Anthropic does not support non-Claude models behind a gateway: expect missing features."
    )


def arguments(argv):
    """Parse the command line.

    Args:
        argv: the arguments after the program name.

    Returns:
        argparse.Namespace: the parsed values.

    Raises:
        SystemExit: on a usage error or --help.
    """
    parser = argparse.ArgumentParser(prog="ai-models.py", description="Gateway model catalogue.")
    commands = parser.add_subparsers(dest="command", required=True)
    show = commands.add_parser("list", help="the models, or the chain of a role")
    show.add_argument("--role")
    pin = commands.add_parser("use", help="pin the first model of a role")
    pin.add_argument("role")
    pin.add_argument("model", help="a model name, or - to follow the table order")
    commands.add_parser("generate", help="write ai-stack/litellm/*.yaml")
    commands.add_parser("check", help="fail when those files are stale")
    switch = commands.add_parser("claude", help="Claude Code through the gateway, per project")
    switch.add_argument("state", choices=("on", "off"))
    switch.add_argument("--data", choices=CLASSES)
    switch.add_argument("--write", action="store_true")
    switch.add_argument("--project", default=os.getcwd())
    for command in (show, pin, switch):
        command.add_argument("--demo", action="store_true")
    return parser.parse_args(argv)


def main(argv=None, root=ROOT):
    """Run one command.

    Args:
        argv: the arguments; None takes them from the process.
        root: folder that holds ai-stack/.

    Returns:
        int: 0 on success, 1 when a rule is broken or the files are stale.
    """
    args = arguments(argv)
    path = os.path.join(root, CATALOG)
    try:
        text = read(path)
        if args.command == "use":
            text = use(text, args.role, args.model, args.demo)
        catalog = parse(text)
        if args.command == "list":
            print("\n".join(listing(catalog, args.role, args.demo)))
        elif args.command == "claude":
            claude(catalog, args)
        elif args.command == "check":
            old = stale(root, catalog)
            if old:
                print(f"[ai-models] stale, run generate: {', '.join(old)}", file=sys.stderr)
                return 1
        else:
            if args.command == "use":
                write(path, text)
            write_gateway(root, catalog)
            print("[ai-models] written. Restart: docker compose up -d --force-recreate litellm")
    except CatalogError as error:
        print(f"[ai-models] {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
