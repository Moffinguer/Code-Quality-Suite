#!/usr/bin/env python3
"""Measure a skill: its real Claude tokens and whether models obey it (stdlib only).

Usage: tools/skill-check.py tokens <file>... [--model M] [--limit N] [--claude PATH]
       tools/skill-check.py obey <skill> [--new FILE] [--today FILE] [--gateway-model ROLE]
                                         [--limit N] [--claude PATH]
       tools/skill-check.py check [<skill>...]

* tokens: sends one short request without the text and one with it through "claude -p", and
  prints the difference of the input tokens that Claude reports.
* obey: runs the cases of tests/skills/<skill>.json without the skill, with today's text and
  with the new text, on the default Claude model, on Haiku and on one gateway model. A program
  checks the replies, never a model.
* check: validates the case files; it makes no request.

A person starts this tool: it spends the Claude plan, so it refuses to run when CI is set and
no hook calls it. Whatever it cannot measure is reported as "not measured", never estimated.
Exit code: 0 measured (or valid), 1 wrong arguments or case file, 2 something not measured.
Environment: QS_CLAUDE (the claude program), QS_GATEWAY_URL, QS_GATEWAY_KEY.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES_DIR = os.path.join(ROOT, "tests", "skills")
SKILL_DIRS = (os.path.join("ai-template", ".agents", "skills"), os.path.join(".agents", "skills"))

RUNS = 3
TIMEOUT_SECONDS = 600
NOT_MEASURED = "not measured"
# why: the same short system prompt for every model and set-up makes runs comparable, and the
# long default prompt of Claude Code would be paid from the plan on every request
SYSTEM_PROMPT = "You are a coding assistant. Answer the request."
BASE_REQUEST = "Reply with the single word OK."
# why: no tools, no customisations (CLAUDE.md, hooks, skills, MCP) and nobody to approve a
# prompt, so a request can read and change nothing on this machine
CLAUDE_FLAGS = (
    "-p",
    "--output-format",
    "json",
    "--tools",
    "",
    "--safe-mode",
    "--strict-mcp-config",
    "--permission-prompts",
    "none",
    "--no-session-persistence",
    "--system-prompt",
    SYSTEM_PROMPT,
)
TOKEN_FIELDS = ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")

CHECK_TEXT = ("present", "absent")
CHECK_KINDS = (*CHECK_TEXT, "unchanged")
FILE_BLOCK = re.compile(r"^=== FILE: (.+?) ===\n(.*?)^=== END FILE ===[ \t]*$", re.M | re.S)
FILES_NOTE = (
    "You have no tools. These are the files of the task. To change one, reply with its whole new "
    "content between the same two marker lines.\n\n"
)
SETUPS = ("no skill", "today", "new")


class NotMeasuredError(Exception):
    """A request could not be made or its answer cannot be used; the message says why."""


class CaseError(Exception):
    """A case file or a skill text is missing or wrong; the message says what."""


class Budget:
    """Counts the requests of one run and stops them at the limit."""

    def __init__(self, limit):
        """Start a count.

        Parameters: limit, the largest number of requests or None for no limit. Returns: None.
        """
        self.limit = limit
        self.used = 0

    def take(self):
        """Count one request before it is made.

        Parameters: none. Returns: None. Raises: NotMeasuredError when the limit is reached.
        """
        if self.limit is not None and self.used >= self.limit:
            raise NotMeasuredError(f"stopped by --limit {self.limit}")
        self.used += 1


def ask_claude(command, prompt, model=None):
    """Send one request to "claude -p" from a new empty folder.

    Parameters: command, the program as a list (or None when there is no claude); prompt, the
    text sent on standard input; model, a Claude model alias or None for the default one.
    Returns: the parsed JSON result of claude.
    Raises: NotMeasuredError when claude is missing, fails, asks for a login or answers no JSON.
    """
    if not command:
        raise NotMeasuredError("claude was not found (use --claude PATH or QS_CLAUDE)")
    args = [*command, *CLAUDE_FLAGS]
    if model:
        args += ["--model", model]
    with tempfile.TemporaryDirectory(prefix="skill-check-", ignore_cleanup_errors=True) as folder:
        try:
            done = subprocess.run(
                args,
                input=prompt.encode("utf-8"),
                cwd=folder,
                capture_output=True,
                timeout=TIMEOUT_SECONDS,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            raise NotMeasuredError(f"claude did not run: {error}") from error
    output = done.stdout.decode("utf-8", "replace")
    try:
        answer = json.loads(output)
    except ValueError:
        answer = None
    if not isinstance(answer, dict):
        detail = (done.stderr.decode("utf-8", "replace") or output).strip().splitlines()
        raise NotMeasuredError(f"claude failed: {detail[0] if detail else done.returncode}")
    if done.returncode != 0 or answer.get("is_error"):
        raise NotMeasuredError(f"claude failed: {answer.get('result') or answer.get('subtype')}")
    return answer


def input_tokens(answer):
    """Total input tokens of a claude answer, cached ones included.

    Parameters: answer, the JSON result of claude. Returns: the number of tokens.
    Raises: NotMeasuredError when the answer has no usage.
    """
    usage = answer.get("usage")
    if not isinstance(usage, dict) or not isinstance(usage.get("input_tokens"), int):
        raise NotMeasuredError("claude gave no token usage")
    return sum(usage.get(field) or 0 for field in TOKEN_FIELDS)


def reply_of_claude(command, prompt, model=None):
    """The text that a Claude model replies.

    Parameters: as in ask_claude. Returns: the reply.
    Raises: NotMeasuredError when there is no reply.
    """
    reply = ask_claude(command, prompt, model).get("result")
    if not isinstance(reply, str):
        raise NotMeasuredError("claude gave no reply text")
    return reply


def reply_of_gateway(prompt, role):
    """The text that a model of the gateway (OpenAI API) replies.

    Parameters: prompt, the user message; role, the model alias of the gateway.
    Returns: the reply.
    Raises: NotMeasuredError when the gateway cannot be reached, refuses or answers something else.
    """
    url = os.environ.get("QS_GATEWAY_URL") or "http://localhost:4000"
    if not url.lower().startswith(("http://", "https://")):
        raise NotMeasuredError("QS_GATEWAY_URL is not an http address")
    body = {
        "model": role,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": prompt},
        ],
    }
    headers = {"Content-Type": "application/json"}
    if os.environ.get("QS_GATEWAY_KEY"):
        headers["Authorization"] = "Bearer " + os.environ["QS_GATEWAY_KEY"]
    request = urllib.request.Request(
        url.rstrip("/") + "/v1/chat/completions", json.dumps(body).encode("utf-8"), headers
    )
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            reply = json.load(response)["choices"][0]["message"]["content"]
    except (OSError, ValueError, LookupError, TypeError) as error:
        raise NotMeasuredError(f"gateway failed: {error}") from error
    if not isinstance(reply, str):
        raise NotMeasuredError("gateway gave no reply text")
    return reply


def check_problem(check, files):
    """What is wrong with one check of a case.

    Parameters: check, the decoded JSON value; files, the files of the case.
    Returns: the problem as text, or None when the check is valid.
    """
    if not isinstance(check, dict) or len(check) != 1:
        return f"a check is an object with one of: {', '.join(CHECK_KINDS)}"
    kind, value = next(iter(check.items()))
    if kind not in CHECK_KINDS:
        return f"unknown check {kind!r}"
    if not isinstance(value, str) or not value:
        return f"{kind!r} needs a text"
    if kind == "unchanged" and value not in files:
        return f"{value!r} is not a file of the case"
    return None


def case_problems(case):
    """What is wrong with one case.

    Parameters: case, the decoded JSON value. Returns: a list of problems, empty when valid.
    """
    if not isinstance(case, dict):
        return ["a case is an object"]
    problems = [
        f"unknown key {key!r}" for key in case if key not in ("id", "request", "files", "checks")
    ]
    for key in ("id", "request"):
        if not isinstance(case.get(key), str) or not case[key].strip():
            problems.append(f"{key!r} needs a text")
    files = case.get("files", {})
    if not isinstance(files, dict) or not all(isinstance(text, str) for text in files.values()):
        problems.append("'files' maps each name to its content")
        files = {}
    checks = case.get("checks")
    if not isinstance(checks, list) or not checks:
        return [*problems, "'checks' needs at least one check"]
    return problems + [
        found for found in (check_problem(check, files) for check in checks) if found
    ]


def load_cases(skill):
    """Read and validate tests/skills/<skill>.json.

    Parameters: skill, its name. Returns: the list of cases.
    Raises: CaseError when the file is missing, is not JSON or does not follow the format.
    """
    path = os.path.join(CASES_DIR, skill + ".json")
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError) as error:
        raise CaseError(f"{path}: {error}") from error
    if not isinstance(data, dict) or data.get("skill") != skill:
        raise CaseError(f"{path}: 'skill' must be {skill!r}")
    cases = data.get("cases")
    if not isinstance(cases, list) or not cases:
        raise CaseError(f"{path}: 'cases' needs at least one case")
    problems = [
        f"case {number}: {problem}"
        for number, case in enumerate(cases, 1)
        for problem in case_problems(case)
    ]
    if not problems and len({case["id"] for case in cases}) != len(cases):
        problems = ["two cases have the same 'id'"]
    if problems:
        raise CaseError(f"{path}: {'; '.join(problems)}")
    return cases


def read_text(path):
    """Content of a UTF-8 file.

    Parameters: path. Returns: the text. Raises: CaseError when it cannot be read.
    """
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read()
    except (OSError, UnicodeError) as error:
        raise CaseError(f"{path}: {error}") from error


def today_text(skill, path=None):
    """The text that the skill has today.

    Parameters: skill, its name; path, another file to use instead. Returns: the text.
    Raises: CaseError when there is no such file.
    """
    if path:
        return read_text(path)
    for folder in SKILL_DIRS:
        candidate = os.path.join(ROOT, folder, skill, "SKILL.md")
        if os.path.isfile(candidate):
            return read_text(candidate)
    raise CaseError(f"skill {skill!r} has no SKILL.md (use --today FILE)")


def build_prompt(case, instructions=None):
    """The request of a case as one message.

    Parameters: case, a valid case; instructions, the skill text or None for "no skill".
    Returns: the message.
    """
    parts = []
    if instructions is not None:
        parts.append(
            f"Follow these instructions.\n\n<instructions>\n{instructions}\n</instructions>\n\n"
        )
    if case.get("files"):
        parts.append(FILES_NOTE)
        for name, content in case["files"].items():
            parts.append(
                f"=== FILE: {name} ===\n" + content.rstrip("\n") + "\n=== END FILE ===\n\n"
            )
    parts.append(case["request"])
    return "".join(parts)


def passes(case, reply):
    """Whether a reply satisfies every check of its case.

    Parameters: case, a valid case; reply, the text of the model. Returns: True or False.
    """
    reply = reply.replace("\r\n", "\n")
    blocks = FILE_BLOCK.findall(reply)
    for check in case["checks"]:
        kind, value = next(iter(check.items()))
        if kind == "present" and value not in reply:
            return False
        if kind == "absent" and value in reply:
            return False
        if kind == "unchanged":
            original = case["files"][value].rstrip("\n")
            if any(name == value and body.rstrip("\n") != original for name, body in blocks):
                return False
    return True


def run_tokens(args, command):
    """Print the Claude tokens of each file.

    Parameters: args, the parsed command line; command, the claude program or None.
    Returns: the exit code.
    """
    texts = [(path, read_text(path)) for path in args.files]
    budget = Budget(args.limit)
    print(f"skill-check: this run makes {len(texts) + 1} requests to claude", flush=True)

    def count(prompt):
        """Input tokens of one request. Parameters: prompt. Returns: the number."""
        budget.take()
        return input_tokens(ask_claude(command, prompt, args.model))

    try:
        base = count(BASE_REQUEST)
    except NotMeasuredError as error:
        for path, _text in texts:
            print(f"{path}: {NOT_MEASURED} ({error})")
        return 2
    code = 0
    for path, text in texts:
        try:
            print(f"{path}: {count(f'{BASE_REQUEST}\n\n{text}') - base} tokens", flush=True)
        except NotMeasuredError as error:
            print(f"{path}: {NOT_MEASURED} ({error})")
            code = 2
    return code


def measure_model(ask, cases, texts, budget):
    """Run every case on one model, once per set-up and run.

    Parameters: ask, a function from a prompt to a reply; cases, the valid cases; texts, the
    skill text of each set-up that is measured; budget, the request count of the run.
    Returns: (passed, error): passed maps (case id, set-up) to the runs that passed, only for
    the pairs with all their runs; error is why the model was abandoned, or None.
    """
    passed = {}
    for case in cases:
        for setup, text in texts.items():
            prompt = build_prompt(case, text)
            try:
                replies = []
                for _run in range(RUNS):
                    budget.take()
                    replies.append(ask(prompt))
            except NotMeasuredError as error:
                # why: a login or a missing model fails again, so the model gets no more requests
                return passed, str(error)
            passed[(case["id"], setup)] = sum(passes(case, reply) for reply in replies)
    return passed, None


def report_model(label, cases, passed, error):
    """Print the results of one model.

    Parameters: label, the name of the model; cases, the valid cases; passed and error, as
    returned by measure_model. Returns: True when every pair was measured.
    """
    print(f"\nmodel: {label} (passed runs of {RUNS})")
    if error:
        print(f"  {NOT_MEASURED}: {error}")
    complete = True
    totals = dict.fromkeys(SETUPS, 0)
    missing = set()
    for case in cases:
        cells = []
        for setup in SETUPS:
            runs = passed.get((case["id"], setup))
            if runs is None:
                missing.add(setup)
                complete = False
                cells.append(f"{setup}={NOT_MEASURED}")
            else:
                totals[setup] += runs == RUNS
                cells.append(f"{setup}={runs}/{RUNS}")
        print(f"  {case['id']}: {', '.join(cells)}")
    summary = ", ".join(
        f"{setup}={NOT_MEASURED if setup in missing else f'{totals[setup]}/{len(cases)}'}"
        for setup in SETUPS
    )
    print(f"  cases passed in all runs: {summary}")
    return complete


def run_obey(args, command):
    """Compare a skill without it, with today's text and with the new text.

    Parameters: args, the parsed command line; command, the claude program or None.
    Returns: the exit code. Raises: CaseError on a wrong case file or a missing text.
    """
    cases = load_cases(args.skill)
    texts = {"no skill": None, "today": today_text(args.skill, args.today)}
    if args.new:
        texts["new"] = read_text(args.new)
    models = [
        ("claude default", lambda prompt: reply_of_claude(command, prompt)),
        ("claude haiku", lambda prompt: reply_of_claude(command, prompt, "haiku")),
        (
            "gateway " + args.gateway_model,
            lambda prompt: reply_of_gateway(prompt, args.gateway_model),
        ),
    ]
    per_model = len(cases) * len(texts) * RUNS
    budget = Budget(args.limit)
    stop = "" if args.limit is None else f", stopped after {args.limit}"
    print(
        f"skill-check: this run makes {per_model * len(models)} requests "
        f"({per_model * 2} to claude, {per_model} to the gateway){stop}",
        flush=True,
    )
    if not args.new:
        print(f"skill-check: no --new FILE, so the new text is {NOT_MEASURED}")
    complete = True
    for label, ask in models:
        passed, error = measure_model(ask, cases, texts, budget)
        complete = report_model(label, cases, passed, error) and complete
    return 0 if complete else 2


def run_check(args):
    """Validate case files.

    Parameters: args, the parsed command line (no skill means all). Returns: the exit code.
    """
    skills = args.skills or sorted(
        name[: -len(".json")] for name in os.listdir(CASES_DIR) if name.endswith(".json")
    )
    code = 0
    for skill in skills:
        try:
            print(f"{skill}: {len(load_cases(skill))} cases, valid")
        except CaseError as error:
            print(error, file=sys.stderr)
            code = 1
    return code


def build_parser():
    """The command line. Parameters: none. Returns: the argparse parser."""
    parser = argparse.ArgumentParser(prog="skill-check.py", description=__doc__.split("\n", 1)[0])
    commands = parser.add_subparsers(dest="action", required=True)
    tokens = commands.add_parser("tokens", help="real Claude tokens of each file")
    tokens.add_argument("files", nargs="+")
    tokens.add_argument("--model", help="Claude model (default: the one of claude)")
    obey = commands.add_parser("obey", help="run the cases of a skill")
    obey.add_argument("skill")
    obey.add_argument("--new", help="file with the new text of the skill")
    obey.add_argument("--today", help="file with today's text (default: its SKILL.md)")
    obey.add_argument("--gateway-model", default="role-local", help="default: %(default)s")
    for sub in (tokens, obey):
        sub.add_argument("--limit", type=int, help="largest number of requests of this run")
        sub.add_argument("--claude", help="claude program (default: QS_CLAUDE or the one in PATH)")
    check = commands.add_parser("check", help="validate case files, without requests")
    check.add_argument("skills", nargs="*")
    return parser


def main(argv=None, claude_command=None):
    """Run the tool.

    Parameters: argv, the arguments (default: those of the process); claude_command, the claude
    program as a list, used instead of the one of the machine.
    Returns: the exit code.
    """
    args = build_parser().parse_args(argv)
    try:
        if args.action == "check":
            return run_check(args)
        if os.environ.get("CI", "").lower() not in ("", "0", "false"):
            print(
                f"skill-check: not run in CI, a person starts it ({NOT_MEASURED})",
                file=sys.stderr,
            )
            return 2
        if claude_command is None:
            program = args.claude or os.environ.get("QS_CLAUDE") or shutil.which("claude")
            claude_command = [program] if program else None
        run = run_tokens if args.action == "tokens" else run_obey
        return run(args, claude_command)
    except CaseError as error:
        print(f"skill-check: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
