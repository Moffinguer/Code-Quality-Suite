"""Refuse the command lines that destroy work, skip the hooks or write a protected file."""

import os
import re
import subprocess
from pathlib import Path

import guard_lex
import guard_paths as paths

# words in front of a command that do not change what it does
PREFIXES = (
    *("sudo", "env", "command", "builtin", "exec", "nohup", "time", "nice", "timeout", "xargs"),
    *("stdbuf", "then", "do", "else", "elif", "if", "while", "until", "!", "{", "}", "&"),
)
SHELLS = ("bash", "sh", "zsh", "dash", "pwsh", "powershell", "cmd")
GIT_VALUE_OPTIONS = ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env")
NO_VERIFY = ("commit", "push", "merge", "rebase", "am", "cherry-pick", "revert", "pull")
COMMIT_VALUE_LETTERS = "mFcCt"
COMMIT_VALUE_OPTIONS = ("--message", "--file", "--author", "--date", "--template", "--trailer")
EVERYTHING = (".", "./", ":/", "*")
REMOVERS = ("rm", "remove-item", "ri", "del", "rmdir", "rd")
# commands that write or remove every path they are given
WRITERS = (
    *("rm", "tee", "truncate", "mv", "chmod", "unlink", "shred", "remove-item", "ri", "del"),
    *("set-content", "add-content", "out-file", "clear-content", "move-item", "rename-item"),
)
COPIERS = ("cp", "install", "ln", "copy-item")
ASSIGNMENT = re.compile(r"^(\$?[A-Za-z_]\w*)\+?=(.*)$", re.S)
VARIABLE = re.compile(r"\$(?:\{([A-Za-z_]\w*)[^}]*\}|(?:env:)?([A-Za-z_]\w*))", re.I)
BY_HAND = "Do not work around this: tell the person why you need it and let them run it."


class Guard:
    """The state of one command line: current folder, variables and project folders."""

    def __init__(self, cwd: str, roots: list, powershell: bool) -> None:
        """Start in cwd.

        Args:
            cwd: the folder the command line starts in.
            roots: the project folders.
            powershell: True for a PowerShell command line.
        """
        self.cwd = cwd
        self.roots = roots
        self.powershell = powershell
        self.variables: dict = {}
        self.stack: list = []

    def expand(self, word: str) -> str:
        """Replace the known variables of a word; what cannot be told becomes UNKNOWN."""
        if "$(" in word:
            return word.replace(word[word.index("$(") :], paths.UNKNOWN)

        def value(found: re.Match) -> str:
            """Return the value of one variable reference."""
            name = found.group(1) or found.group(2)
            if name == "PWD":
                return self.cwd
            return self.variables.get(name, os.environ.get(name, paths.UNKNOWN))

        return VARIABLE.sub(value, word)

    def assign(self, name: str, value: str) -> None:
        """Remember a variable; the result of mktemp counts as a temporary folder."""
        if re.match(r"\$\(\s*mktemp\b", value):
            value = os.path.join(paths.native("/tmp"), "mktemp")
        self.variables[name.lstrip("$")] = self.expand(value)

    def strip(self, words: list) -> list:
        """Drop assignments and prefix words, leaving the command name first."""
        words = list(words)
        wrapped = False
        while words:
            found = ASSIGNMENT.match(words[0])
            if found:
                self.assign(found.group(1), found.group(2))
            elif words[0] in PREFIXES:
                wrapped = True
            elif not (wrapped and (words[0].startswith("-") or words[0].isdigit())):
                break
            words.pop(0)
        if len(words) > 2 and words[0].startswith("$") and words[1] == "=":
            self.assign(words[0], words[2])
            return []
        return words

    def line(self, text: str) -> str:
        """Check a whole command line; return the reason to refuse it, or ''."""
        for command in guard_lex.split(text, self.powershell):
            if command == guard_lex.OPEN:
                self.stack.append(self.cwd)
            elif command == guard_lex.CLOSE:
                self.cwd = self.stack.pop() if self.stack else self.cwd
            else:
                reason = self.command(command)
                if reason:
                    return reason
        return ""

    def command(self, command: guard_lex.Command) -> str:
        """Check one simple command; return the reason to refuse it, or ''."""
        for target in command.writes:
            reason = self.written(target)
            if reason:
                return reason
        words = self.strip(command.words)
        if not words:
            return ""
        name = words[0].replace("\\", "/").rsplit("/", 1)[-1].lower().removesuffix(".exe")
        args = words[1:]
        if name in ("cd", "pushd", "set-location", "chdir"):
            return self.change_folder(args)
        if name in ("export", "local", "declare"):
            self.strip(args)
        if name == "git":
            return self.git(args)
        if name in SHELLS or name in ("eval", "invoke-expression", "iex"):
            return self.subshell(name, args)
        return self.files(name, args)

    def change_folder(self, args: list) -> str:
        """Follow a cd; it is never refused."""
        target = next((a for a in args if a == "-" or not a.startswith("-")), "~")
        self.cwd = paths.UNKNOWN if target == "-" else paths.resolve(self.expand(target), self.cwd)
        return ""

    def subshell(self, name: str, args: list) -> str:
        """Check the command line given to another shell."""
        if name in ("eval", "invoke-expression", "iex"):
            return self.line(" ".join(args))
        flags = [a.lower() for a in args]
        for i, flag in enumerate(flags[:-1]):
            if flag in ("-command", "/c") or re.match(r"-[a-z]*c$", flag):
                inner = Guard(self.cwd, self.roots, name in ("pwsh", "powershell"))
                return inner.line(" ".join(args[i + 1 :] if name == "cmd" else args[i + 1 : i + 2]))
        return ""

    def written(self, target: str) -> str:
        """Refuse a protected file or folder that a command writes or removes."""
        path = paths.resolve(self.expand(target), self.cwd)
        if path == paths.UNKNOWN:
            name = target.replace("\\", "/").rsplit("/", 1)[-1]
            path = paths.resolve(name, self.cwd) if name == ".quality-rules.json" else path
        if path == paths.UNKNOWN:
            return ""
        kind = paths.protected(path, self.roots)
        if not kind and Path(path).name.lower() in (".claude", ".opencode"):
            kind = "hooks"
        if not kind:
            return ""
        return (
            f"a command writes or removes {path} ({kind}). Edit it with the edit tool, "
            "which accepts stricter changes, or ask the person."
        )

    def files(self, name: str, args: list) -> str:
        """Check a command that removes or writes files."""
        if name in REMOVERS and self.recursive(args):
            for target in self.operands(args):
                reason = self.removal(target)
                if reason:
                    return reason
        targets: list = []
        if name in WRITERS:
            targets = self.operands(args)
        elif name in COPIERS:
            targets = self.operands(args)[-1:]
        elif name in ("sed", "perl") and any(re.match(r"-[a-z]*i|--in-place", a) for a in args):
            targets = self.operands(args)
        elif name == "dd":
            targets = [a[3:] for a in args if a.startswith("of=")]
        for target in targets:
            reason = self.written(target)
            if reason:
                return reason
        return ""

    def operands(self, args: list) -> list:
        """Return the arguments that are not options."""
        return [a for a in args if a and not a.startswith("-") and a not in ("/s", "/q")]

    def recursive(self, args: list) -> bool:
        """Tell whether a removal command was asked to descend into folders."""
        if self.powershell:
            return any(len(a) > 1 and "-recurse".startswith(a.lower()) for a in args) or any(
                re.match(r"-[a-z]*r[a-z]*$", a, re.I) and len(a) < 5 for a in args
            )
        return any(a == "--recursive" or re.match(r"-[a-zA-Z]*[rR]", a) for a in args)

    def removal(self, target: str) -> str:
        """Judge one target of a recursive removal; return the reason to refuse it, or ''."""
        word = self.expand(target)
        parts = word.replace("\\", "/").split("/")
        stars = [i for i, part in enumerate(parts) if part in ("*", ".*", ".??*", ".[!.]*")]
        if stars:
            word = "/".join(parts[: stars[0]]) or ("/" if word.startswith("/") else ".")
        found = [word] if not re.search(r"[*?\[]", word) else paths.matches(word, self.cwd)
        for item in found:
            path = paths.resolve(item, self.cwd)
            if path == paths.UNKNOWN:
                return (
                    f"recursive removal of '{target}': the hook cannot tell where it points. "
                    "Write the path out."
                )
            reason = self.removal_of(path)
            if reason:
                return f"recursive removal of {path}: {reason} {BY_HAND}"
        return ""

    def removal_of(self, path: str) -> str:
        """Tell why a folder must not be removed, or ''."""
        if any(paths.inside(root, path) for root in self.roots):
            return "it holds the whole project and its history."
        ours = any(paths.inside(path, root) for root in self.roots)
        scratch = not ours and paths.temporary(path)
        if ".git" in (p.lower() for p in Path(path).parts) and not scratch:
            return "it belongs to a .git folder."
        return "" if ours or scratch else "it is outside the project."

    def git(self, args: list) -> str:
        """Check a git command; return the reason to refuse it, or ''."""
        folder = self.cwd
        while args and args[0].startswith("-"):
            option = args.pop(0)
            value = args.pop(0) if option in GIT_VALUE_OPTIONS and args else ""
            if option == "-C":
                folder = paths.resolve(self.expand(value), folder)
            elif option in ("-c", "--config-env") and value.lower().startswith("core.hookspath"):
                return f"`git -c core.hooksPath` skips the hooks. {BY_HAND}"
        if not args:
            return ""
        return self.git_verb(args[0], args[1:], folder)

    def git_verb(self, verb: str, rest: list, folder: str) -> str:
        """Check a git subcommand run in folder; return the reason to refuse it, or ''."""
        options = rest[: rest.index("--")] if "--" in rest else rest
        reason = ""
        if verb == "config":
            reason = self.git_config(rest)
        elif verb in NO_VERIFY and self.skips_hooks(verb, options):
            reason = f"`git {verb}` with --no-verify (or commit -n) skips the hooks. {BY_HAND}"
        elif verb == "push":
            reason = self.git_push(options)
        elif verb == "clean":
            reason = self.git_clean(options)
        elif verb in ("reset", "checkout", "restore", "switch"):
            reason = self.git_discard(verb, rest, folder)
        return reason

    def skips_hooks(self, verb: str, options: list) -> bool:
        """Tell whether the options of a git command skip its hooks."""
        skip = False
        for option in options:
            if skip:
                skip = False
            elif option == "--no-verify":
                return True
            elif verb != "commit":
                continue
            elif option in COMMIT_VALUE_OPTIONS:
                skip = True
            elif re.match(r"-[A-Za-z]", option):
                for i, letter in enumerate(option[1:], 1):
                    if letter == "n":
                        return True
                    if letter in COMMIT_VALUE_LETTERS:
                        skip = i == len(option) - 1
                        break
                    if letter in "Su":
                        break
        return False

    def git_config(self, args: list) -> str:
        """Refuse setting or removing core.hooksPath."""
        low = [a.lower() for a in args]
        if "core.hookspath" not in low or any(a.startswith(("--get", "--list")) for a in low):
            return ""
        changes = low.index("core.hookspath") < len(low) - 1 or "--unset" in low or "unset" in low
        if changes and low[0] != "get":
            return f"changing core.hooksPath disables the hooks. {BY_HAND}"
        return ""

    def git_push(self, options: list) -> str:
        """Refuse a forced push."""
        for option in options:
            forced = option.startswith(("--force", "+")) or option == "--mirror"
            if forced or re.match(r"-[a-zA-Z]*f", option):
                return f"forced push ({option}) rewrites the history of the server. {BY_HAND}"
        return ""

    def git_clean(self, options: list) -> str:
        """Refuse `git clean -f`, unless it only lists."""
        short = [o for o in options if re.match(r"-[a-zA-Z]", o)]
        forced = "--force" in options or any("f" in o for o in short)
        dry = "--dry-run" in options or any("n" in o for o in short)
        if forced and not dry:
            return f"`git clean -f` deletes untracked files for good. {BY_HAND}"
        return ""

    def git_discard(self, verb: str, args: list, folder: str) -> str:
        """Refuse a command that throws uncommitted changes away, when there are some."""
        lossy, columns, scope = discard_of(verb, args)
        if not lossy:
            return ""
        state = unsaved(folder, scope, columns)
        if not state:
            return ""
        return f"`git {verb}` would destroy {state}. Commit them first, or {BY_HAND.lower()}"


def discard_of(verb: str, args: list) -> tuple:
    """Tell what a reset, switch, checkout or restore would throw away.

    Args:
        verb: the git subcommand.
        args: its arguments.

    Returns:
        tuple: (whether it discards, the status columns it loses, the pathspec it is limited to).
    """
    options = {a for a in args if a.startswith("-")}
    everything = any(a in EVERYTHING for a in args)
    scope = ["."] if everything and ":/" not in args else []
    both = (0, 1)
    if verb == "reset":
        return "--hard" in options, both, []
    forced = bool(options & {"--force", "-f"})
    if verb == "switch":
        return forced or "--discard-changes" in options, both, []
    if verb == "checkout":
        named = any(a not in EVERYTHING and not a.startswith("-") for a in args)
        return forced or everything, both if forced or named else (1,), scope
    staged = bool(options & {"--staged", "-S"})
    worktree = not staged or bool(options & {"--worktree", "-W"})
    source = any(o.startswith(("-s", "--source")) for o in options)
    return everything and worktree, both if staged or source else (1,), scope


def unsaved(folder: str, scope: list, columns: tuple) -> str:
    """Describe the uncommitted changes of tracked files that a command would lose.

    Args:
        folder: the folder git runs in, or UNKNOWN.
        scope: pathspec that limits the look, [] for the whole work tree.
        columns: the columns of `git status --porcelain` that count (0 index, 1 work tree).

    Returns:
        str: a description, '' when nothing would be lost or folder is not a work tree.
    """
    if folder == paths.UNKNOWN:
        return "changes in a folder the hook cannot tell (name it with git -C)"
    try:
        out = subprocess.run(
            ["git", "-C", folder, "status", "--porcelain", "--untracked-files=no", "--", *scope],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=5,
            env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"},
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    lost = [ln for ln in out.stdout.splitlines() if any(ln[c] != " " for c in columns)]
    return f"{len(lost)} uncommitted change(s) in {folder}" if lost else ""


def refusal(line: str, cwd: str, powershell: bool = False) -> str:
    """Return the reason to refuse a command line, '' when it may run.

    Args:
        line: the command line.
        cwd: the folder it starts in.
        powershell: True for the PowerShell tool.
    """
    return Guard(cwd, paths.project_roots(cwd), powershell).line(line)
