"""Where a path of a tool call points: inside the project, temporary, or protected."""

import glob
import os
import re
import tempfile
from itertools import pairwise
from pathlib import Path

SUITE = Path(__file__).resolve().parents[3]
UNKNOWN = "\0"


def native(text: str) -> str:
    """Return a path as this system writes it (Git Bash spellings `/c/x` and `/tmp` on Windows)."""
    if os.name != "nt":
        return text
    text = text.replace("\\", "/")
    drive = re.match(r"/(?:cygdrive/)?([A-Za-z])(/|$)", text)
    if drive:
        return f"{drive.group(1)}:/{text[drive.end() :]}"
    if text == "/tmp" or text.startswith("/tmp/"):
        return tempfile.gettempdir() + text[4:]
    return text


def resolve(text: str, cwd: str) -> str:
    """Return the real absolute path of text, relative paths taken from cwd.

    Args:
        text: the path as written.
        cwd: the current folder, or UNKNOWN.

    Returns:
        str: the path, or UNKNOWN when it cannot be told.
    """
    text = native(os.path.expanduser(text))
    if UNKNOWN in text or (cwd == UNKNOWN and not os.path.isabs(text)):
        return UNKNOWN
    return os.path.realpath(os.path.join(native(cwd), text))


def inside(path: str, folder: str) -> bool:
    """Tell whether path is folder or lies under it."""
    one, other = os.path.normcase(path), os.path.normcase(folder).rstrip(os.sep)
    return one == other or one.startswith(other + os.sep)


def temporary(path: str) -> bool:
    """Tell whether path lies strictly under a temporary folder of the system."""
    folders = [tempfile.gettempdir(), os.environ.get("TMPDIR", ""), native("/tmp")]
    return any(
        inside(path, os.path.realpath(f)) and not inside(os.path.realpath(f), path)
        for f in folders
        if f
    )


def work_tree(folder: str) -> str:
    """Return the folder of the git work tree that holds folder, or '' outside one."""
    path = Path(folder)
    for candidate in (path, *path.parents):
        if (candidate / ".git").exists():
            return str(candidate)
    return ""


def project_roots(cwd: str) -> list:
    """Return the project folders: the session's one and the work tree of cwd.

    A work tree that contains the home folder is not a project.
    """
    home = os.path.realpath(os.path.expanduser("~"))
    declared = os.environ.get("CLAUDE_PROJECT_DIR", "")
    roots = [resolve(declared, cwd)] if declared else []
    tree = work_tree(resolve(".", cwd))
    if tree and not inside(home, tree):
        roots.append(tree)
    return roots or [resolve(".", cwd)]


def protected(path: str, roots: list) -> str:
    """Tell what kind of protected file or folder a path is.

    Args:
        path: a resolved path.
        roots: the project folders.

    Returns:
        str: 'suite', 'rules', 'settings', 'opencode', 'hooks', or '' when it is not protected.
    """
    in_project = any(inside(path, root) for root in roots)
    if not in_project:
        if inside(path, str(SUITE)):
            return "suite"
        if temporary(path):
            return ""
    parts = [p.lower() for p in Path(path).parts]
    name, parent = parts[-1], parts[-2] if len(parts) > 1 else ""
    # why: the suite's own repository keeps the files that it installs under ai-template/
    if "ai-template" in parts:
        return ""
    kinds = {
        ".quality-rules.json": "rules",
        "opencode.json": "opencode",
        "opencode.jsonc": "opencode",
    }
    if parent == ".claude":
        kinds |= {"settings.json": "settings", "settings.local.json": "settings"}
    # why: OpenCode loads its guard plugin from either spelling of the plugins folder
    hooks = {(".claude", "hooks"), (".git", "hooks"), (".git", "config")}
    hooks |= {(".opencode", "plugins"), (".opencode", "plugin")}
    return kinds.get(name, "hooks" if hooks & set(pairwise(parts)) else "")


def matches(pattern: str, cwd: str) -> list:
    """Return the existing paths of a shell glob, or the pattern itself when there are none."""
    text = native(os.path.expanduser(pattern))
    full = text if os.path.isabs(text) or cwd == UNKNOWN else os.path.join(native(cwd), text)
    return sorted(glob.glob(full)) or [text]
