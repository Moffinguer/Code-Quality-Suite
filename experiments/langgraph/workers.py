"""The agents that do a task: a simulated one for the tests and `claude -p`."""

import json
import re
import shutil
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

TIMEOUT_SECONDS = 3600


@dataclass
class Result:
    """What one execution of a worker reports."""

    usage: dict = field(default_factory=dict)
    pending: list[str] = field(default_factory=list)
    error: str = ""


def simulated(prompt: str, copy: Path, attempt: int, accept_edits: bool) -> Result:
    """Write a file in the copy instead of calling a model.

    Words of the prompt drive it: "fail:N" leaves a marker the test gate rejects in the first N
    attempts, "deny" reports an action that needed a permission, "idle" changes nothing.

    :param prompt: text the worker is asked to do.
    :param copy: copy of the repository to work in.
    :param attempt: attempt number, starting at 1.
    :param accept_edits: unused, part of the common signature of the workers.
    :returns: invented token counts and the pending permissions.
    """
    words = prompt.split()
    failures = re.search(r"\bfail:(\d+)", prompt)
    failing = failures is not None and attempt <= int(failures.group(1))
    if "idle" not in words:
        out = copy / "lg-simulated.txt"
        old = out.read_text(encoding="utf-8") if out.exists() else ""
        line = f"attempt {attempt}{' SIMULATED_FAIL' if failing else ''}\n"
        out.write_bytes((old.replace(" SIMULATED_FAIL", "") + line).encode())
    pending = ["Bash: rm -rf build"] if "deny" in words else []
    usage = {"input_tokens": len(prompt) // 4, "output_tokens": 10}
    return Result(usage=usage, pending=pending)


def parse_claude(text: str) -> Result:
    """Read the JSON that `claude -p --output-format json` prints.

    :param text: standard output of the command.
    :returns: token counts, cost, denied actions and the error the run reported, if any.
    :raises ValueError: when the text is not the expected JSON object.
    """
    data = json.loads(text)
    if not isinstance(data, dict):
        raise ValueError("the output is not a JSON object")
    tokens = data.get("usage") or {}
    usage = {
        "input_tokens": tokens.get("input_tokens"),
        "output_tokens": tokens.get("output_tokens"),
        "cache_read": tokens.get("cache_read_input_tokens"),
        "cache_write": tokens.get("cache_creation_input_tokens"),
        "cost": data.get("total_cost_usd"),
    }
    pending = [
        f"{denial.get('tool_name')}: {json.dumps(denial.get('tool_input'))}"
        for denial in data.get("permission_denials") or []
    ]
    error = ""
    if data.get("is_error"):
        error = str(data.get("result") or data.get("subtype") or "error")
    return Result(usage=usage, pending=pending, error=error)


def claude(prompt: str, copy: Path, attempt: int, accept_edits: bool) -> Result:
    """Run `claude -p` in the copy of the repository.

    No option that skips permissions is ever passed: what needs one is denied by Claude Code
    and returned as pending.

    :param prompt: text the worker is asked to do, sent on standard input.
    :param copy: copy of the repository to work in.
    :param attempt: unused, part of the common signature of the workers.
    :param accept_edits: let the agent edit files of its copy without asking.
    :returns: what the run reports; `error` is set when the run failed.
    :raises FileNotFoundError: when the `claude` command is not installed.
    :raises subprocess.TimeoutExpired: when the run takes longer than the limit.
    """
    program = shutil.which("claude")
    if not program:
        raise FileNotFoundError("the `claude` command is not in PATH")
    mode = "acceptEdits" if accept_edits else "default"
    done = subprocess.run(
        [program, "-p", "--output-format", "json", "--permission-mode", mode],
        cwd=copy,
        input=prompt,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=TIMEOUT_SECONDS,
        check=False,
    )
    try:
        result = parse_claude(done.stdout)
    except ValueError:
        return Result(error=(done.stderr or done.stdout or "no output").strip()[-2000:])
    if done.returncode and not result.error:
        result.error = f"claude ended with code {done.returncode}"
    return result


WORKERS = {"claude": claude, "simulated": simulated}
