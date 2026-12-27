"""Tell whether a change of a protected settings file weakens it.

A change passes only when it is provably stricter or neutral: what cannot be classified counts
as weaker, so the person decides.
"""

import json
import sys
from pathlib import Path

SUITE = Path(__file__).resolve().parents[3]
MISSING = object()
LEVELS = ["off", "syntax", "format", "standard", "strict"]
# value orders, from the most permissive to the strictest
ORDERS = {
    "mode": ["off", "warn", "block"],
    "charset": ["any", "utf-8", "ascii"],
    "bom": ["allow", "forbid"],
    "data_class": ["public", "internal", "regulated"],
}
# why: the person may ask the agent in the chat for more or fewer agents at once
FREE = ("agents.max",)
MODE_KEYS = ("mojibake", "files", "enforce")
NEUTRAL = ("$schema", "$comment", "detected_version", "version")
SWITCHES = ("enabled", "conventional", "require_children_merged")
ADD_ONLY = ("select", "extend-select", "forbidden_coauthors", "protected", "commands", "trailers")
RELAXING_WORDS = ("ignore", "exclude", "disable", "allow")
LOWER_IS_STRICTER = ("-C", "-L", "-a", "subject_max", "line-length", "line_length")
HIGHER_IS_STRICTER = ("fail_under", "fail-under")


def policy_defaults(data: dict) -> dict:
    """Return the rules data with the suite's default policy filled in.

    Args:
        data: the parsed rules file.

    Returns:
        dict: a copy with every policy section completed; data unchanged when the engine of the
        suite cannot be imported.
    """
    out = dict(data)
    sys.path.insert(0, str(SUITE / "engine"))
    try:
        import policy  # noqa: PLC0415
    except ImportError:
        return out
    for section, default in policy.DEFAULTS.items():
        if not isinstance(default, dict) or isinstance(out.get(section, {}), dict):
            out[section] = policy.get(data, section)
    out.setdefault("level", "standard")
    out.setdefault("exclude", [])
    return out


def _rank(order: list, value: object) -> int:
    """Return the position of value in order, or -1 when it is not one of them."""
    return order.index(value) if isinstance(value, str) and value in order else -1


def _members(value: object) -> set:
    """Return the entries of a list, an object or a single value as comparable texts."""
    if value is MISSING:
        return set()
    if isinstance(value, dict):
        return {json.dumps([k, v], sort_keys=True) for k, v in value.items()}
    items = value if isinstance(value, list) else [value]
    return {json.dumps(item, sort_keys=True) for item in items}


def _is_number(value: object) -> bool:
    """Tell whether value is a JSON number."""
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _relaxes_number(key: str, old: object, new: object) -> bool:
    """Tell whether a limit got looser; an unknown limit or a missing side counts as looser."""
    if not (_is_number(old) and _is_number(new)):
        return True
    if key in LOWER_IS_STRICTER or key.startswith("max"):
        return new > old  # type: ignore[operator]
    if key in HIGHER_IS_STRICTER or key.startswith("min"):
        return new < old  # type: ignore[operator]
    return True


def _relaxes_list(key: str, old: object, new: object) -> "bool | None":
    """Judge a list-like key; None when the key is not one."""
    if key in ADD_ONLY:
        return not _members(old) <= _members(new)
    if key == "types":
        if old == ["*"]:
            return False
        return not _members(new) <= _members(old)
    if key == "extend-words" or any(word in key for word in RELAXING_WORDS):
        return not _members(new) <= _members(old)
    return None


def _relaxes(key: str, old: object, new: object, level: str) -> bool:
    """Tell whether changing key from old to new weakens the rules.

    Args:
        key: the name of the changed entry.
        old: the value before, or MISSING.
        new: the value after, or MISSING.
        level: the top level of the rules before the change, inherited when a level is unset.

    Returns:
        bool: True when the change is weaker or cannot be shown to be stricter.
    """
    if key in SWITCHES:
        return old is not False and new is not MISSING and new is not True
    if key == "level":
        before, after = (level if v in (MISSING, None, "inherit") else v for v in (old, new))
        return _rank(LEVELS, after) < max(_rank(LEVELS, before), 0)
    order = ORDERS["mode"] if key in MODE_KEYS else ORDERS.get(key)
    if order:
        top = len(order) - 1
        return _rank(order, new) < (top if old is MISSING else _rank(order, old))
    listed = _relaxes_list(key, old, new)
    if listed is not None:
        return listed
    return _relaxes_number(key, old, new)


def _walk(path: str, pair: tuple, level: str, found: list) -> None:
    """Collect in found the weaker changes under one entry.

    Args:
        path: the dotted path of the entry.
        pair: the (old, new) values, MISSING when absent.
        level: the top level of the rules before the change.
        found: the list of messages, extended in place.
    """
    old, new = pair
    key = path.rsplit(".", 1)[-1]
    if old == new or key in NEUTRAL or path in FREE:
        return
    objects = [v for v in pair if isinstance(v, dict)]
    whole = key == "extend-words" or any(word in key for word in RELAXING_WORDS[:2])
    if objects and not whole and all(v is MISSING or isinstance(v, dict) for v in pair):
        before, after = ({} if v is MISSING else v for v in pair)
        for name in [*before, *(k for k in after if k not in before)]:
            sub = (before.get(name, MISSING), after.get(name, MISSING))
            _walk(f"{path}.{name}".lstrip("."), sub, level, found)
        return
    if _relaxes(key, old, new, level):
        shown = ("unset" if v is MISSING else json.dumps(v)[:60] for v in pair)
        found.append(f"{path}: {' -> '.join(shown)}")


def rules_weakened(before: dict, after: dict) -> list:
    """Compare two versions of .quality-rules.json.

    Args:
        before: the rules as they are ({} for a new file).
        after: the rules the edit would leave.

    Returns:
        list[str]: one 'path: old -> new' line per change that is not stricter; empty to pass.
    """
    old, new = policy_defaults(before), policy_defaults(after)
    found: list = []
    _walk("", (old, new), str(old.get("level", "standard")), found)
    return found


def settings_weakened(before: dict, after: dict) -> list:
    """Compare two versions of a Claude Code settings file.

    Args:
        before: the settings as they are ({} for a new file).
        after: the settings the edit would leave.

    Returns:
        list[str]: the changes other than new deny or ask rows and removed allow rows.
    """
    found = [
        f"{key} changes"
        for key in sorted(set(before) | set(after))
        if key not in ("permissions", "$schema") and before.get(key) != after.get(key)
    ]
    old, new = (dict(data.get("permissions") or {}) for data in (before, after))
    deny, ask, allow = (
        [_members(p.pop(kind, MISSING)) for p in (old, new)] for kind in ("deny", "ask", "allow")
    )
    if not deny[0] <= deny[1]:
        found.append("a deny row is removed")
    if not ask[0] <= ask[1] | deny[1]:
        found.append("an ask row is removed")
    if not allow[1] <= allow[0]:
        found.append("an allow row is added")
    if old != new:
        found.append("another permission setting changes")
    return found


def _verdicts(node: object, path: tuple, inside: bool, found: dict) -> None:
    """Collect in found every verdict under a 'permission' key of an OpenCode configuration."""
    if isinstance(node, dict):
        for key, value in node.items():
            _verdicts(value, (*path, key), inside or key == "permission", found)
    elif inside:
        found[path] = node


def opencode_weakened(before: dict, after: dict) -> list:
    """Compare the permissions and the plugins of two versions of opencode.json.

    Args:
        before: the configuration as it is ({} for a new file).
        after: the configuration the edit would leave.

    Returns:
        list[str]: the permissions that are removed, relaxed or newly allowed, and any change of
        the plugins, since an entry there can switch this guard off.
    """
    old: dict = {}
    new: dict = {}
    _verdicts(before, (), False, old)
    _verdicts(after, (), False, new)
    found = [
        ".".join(path)
        for path in sorted(set(old) | set(new))
        if _relaxes_verdict(old.get(path), new.get(path))
    ]
    changed = [k for k in ("plugin", "plugins") if before.get(k, []) != after.get(k, [])]
    return found + [f"{key} changes" for key in changed]


def _relaxes_verdict(old: object, new: object) -> bool:
    """Tell whether an OpenCode permission got looser; None stands for an absent one."""
    order = ["allow", "ask", "deny"]
    if old == new or (new is None and old == "allow"):
        return False
    if old is None:
        return _rank(order, new) < 1
    return _rank(order, new) < max(_rank(order, old), 0)
