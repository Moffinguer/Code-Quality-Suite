"""PreToolUse hook: read the call on stdin, exit 2 with the reason on stderr to refuse it.

A failure of the hook itself never blocks: it warns and lets the call pass.
"""

import json
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import guard_paths as paths  # noqa: E402

SHELL_TOOLS = ("Bash", "PowerShell")
JSON_COMMENT = re.compile(r'("(?:\\.|[^"\\])*")|//[^\n]*|/\*.*?\*/', re.S)


def read_text(path: str) -> str:
    """Return the text of a file with LF line ends, '' when it does not exist."""
    if not os.path.isfile(path):
        return ""
    with open(path, encoding="utf-8-sig", errors="replace") as handle:
        return handle.read()


def edited(tool: str, args: dict, text: str) -> "str | None":
    """Return the content the edit would leave, None when the tool itself will reject it.

    Args:
        tool: Edit, Write or MultiEdit.
        args: the tool input.
        text: the current content.
    """
    if tool == "Write":
        return str(args.get("content", ""))
    for edit in args.get("edits", [args]):
        old = str(edit.get("old_string", "")).replace("\r\n", "\n")
        new = str(edit.get("new_string", "")).replace("\r\n", "\n")
        if old and old not in text:
            return None
        text = text.replace(old, new, -1 if edit.get("replace_all") else 1) if old else new
    return text


def weakened(kind: str, before: str, after: str) -> list:
    """Return the changes that weaken a protected JSON file."""
    import guard_rules  # noqa: PLC0415

    compare = {
        "rules": guard_rules.rules_weakened,
        "settings": guard_rules.settings_weakened,
        "opencode": guard_rules.opencode_weakened,
    }[kind]

    def parse(text: str) -> object:
        """Read JSON; OpenCode also accepts comments, dropped outside strings."""
        if kind == "opencode":
            text = JSON_COMMENT.sub(r"\1", text)
        return json.loads(text)

    try:
        old = parse(before) if before.strip() else {}
    except ValueError:
        old = {}
    try:
        new = parse(after) if after.strip() else {}
    except ValueError:
        return ["the result is not valid JSON"]
    if not isinstance(new, dict) or not isinstance(old, dict):
        return ["the result is not a JSON object"]
    return compare(old, new)


def file_refusal(tool: str, args: dict, cwd: str) -> str:
    """Return the reason to refuse an edit of a protected file, '' when it may happen."""
    path = paths.resolve(str(args.get("file_path", "")), cwd)
    kind = paths.protected(path, paths.project_roots(cwd))
    if not kind:
        return ""
    if kind == "suite":
        return f"{path} belongs to the installed quality suite. Ask the person."
    if kind == "hooks":
        if "/.git/" not in path.replace("\\", "/") and not os.path.exists(path):
            return ""
        return f"{path} is a hook or git setting that guards the project. Ask the person."
    before = read_text(path)
    after = edited(tool, args, before)
    found = [] if after is None else weakened(kind, before, after)
    if not found:
        return ""
    return (
        f"this edit weakens {path} ({'; '.join(found[:5])}). Only stricter changes pass. "
        "Fix the code instead; if the change is really needed, explain why to the person "
        "and ask them to make it."
    )


def refusal(payload: dict) -> str:
    """Return the reason to refuse the call described by a hook payload, '' to let it pass."""
    tool = payload.get("tool_name", "")
    args = payload.get("tool_input") or {}
    cwd = payload.get("cwd") or os.getcwd()
    if tool in SHELL_TOOLS:
        import guard_shell  # noqa: PLC0415

        return guard_shell.refusal(str(args.get("command", "")), cwd, tool == "PowerShell")
    if tool in ("Edit", "Write", "MultiEdit"):
        return file_refusal(tool, args, cwd)
    return ""


def main() -> int:
    """Judge the call on stdin.

    Returns:
        int: 2 to refuse it, else 0.
    """
    try:
        payload = json.loads(sys.stdin.buffer.read().decode("utf-8", errors="replace"))
        reason = refusal(payload)
    except Exception as exc:
        print(json.dumps({"systemMessage": f"qs-guard failed and let the call pass: {exc!r}"}))
        return 0
    if reason:
        sys.stderr.buffer.write(f"qs-guard: refused: {reason}\n".encode())
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
