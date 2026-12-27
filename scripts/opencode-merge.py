#!/usr/bin/env python3
"""Give OpenCode the permission lists of the Claude Code settings template.

Usage: opencode-merge.py merge SETTINGS DEST OWNED CLASS
       opencode-merge.py agent SETTINGS    (the role rows of one agent are read from stdin)
       opencode-merge.py data-class AGENTS_MD

SETTINGS is the settings template with its placeholders already replaced.

merge adds the rows of the suite to DEST (the project's opencode.json, which may hold comments),
keeping every row, comment and key the project wrote. OWNED lists what the suite added (updated
here). With CLASS "regulated" the models of the gateway become role-local.

agent prints the YAML permission entries of one OpenCode agent: the lists of SETTINGS combined
with the "<verdict> <pattern>" rows of its role; the stricter verdict wins.

data-class prints regulated, internal, public or unset.

Exit status: 0 on success, and also when DEST cannot be read (a warning is printed and the file
is left untouched); 1 on a bad command line or an unreadable SETTINGS.
"""

import json
import re
import sys
from fnmatch import fnmatchcase
from pathlib import Path

BOM = "\ufeff"
VERDICTS = ("allow", "ask", "deny")
LOCAL = "litellm/role-local"
ROLE = "litellm/role-"
BASH_ENTRY = re.compile(r"^Bash\((?P<cmd>.+?)(?P<prefix>:\*)?\)$")
READ_ENTRY = re.compile(r"^Read\((?:\./)?(?P<path>.+)\)$")
TRIVIA = re.compile(r"(?:\s|//[^\n]*|/\*.*?\*/)*", re.S)
SAME_LINE = re.compile(r"(?:[ \t]*(?://[^\r\n]*|/\*.*?\*/))*", re.S)
STRING = re.compile(r'"(?:\\.|[^"\\])*"', re.S)
SCALAR = re.compile(r"[^,}\]\s/]+")
TOKENS = re.compile(r'("(?:\\.|[^"\\])*")|//[^\n]*|/\*.*?\*/', re.S)
TRAILING = re.compile(r'("(?:\\.|[^"\\])*")|,(?=\s*[}\]])', re.S)


def plain(text: str) -> object:
    """Read JSON that may hold comments and trailing commas.

    Raises ValueError when it is not valid even without them.
    """
    bare = TOKENS.sub(lambda found: found.group(1) or " ", text)
    return json.loads(TRAILING.sub(lambda found: found.group(1) or "", bare))


class Member:
    """One "key": value of an object, with the text around it so that comments survive."""

    def __init__(self, key: str, value: object, lead: str = "", head: str = "") -> None:
        """Keep the parts of a member.

        Args:
            key: the decoded key.
            value: an Obj, or the raw text of any other value.
            lead: the text before the key.
            head: the text of the key up to its value.
        """
        self.key, self.value, self.lead = key, value, lead
        self.head = head or f"{json.dumps(key)}: "
        self.gap = self.note = ""

    def scalar(self) -> object:
        """Return the decoded value, None for an object."""
        return None if isinstance(self.value, Obj) else plain(str(self.value))


class Obj:
    """A JSON object kept as text parts, so that writing it back changes only what was changed."""

    def __init__(self, members: list, tail: str = "", newline: str = "\n") -> None:
        """Keep the members, the text before the closing brace and the line end of the file."""
        self.members, self.tail, self.newline = members, tail, newline

    def get(self, key: str) -> "Member | None":
        """Return the last member named key, None when there is none."""
        return next((m for m in reversed(self.members) if m.key == key), None)

    def dump(self) -> str:
        """Return the text of the object."""
        out, open_comment = "{", False
        for index, member in enumerate(self.members):
            lead = member.lead
            if open_comment and "\n" not in lead:
                lead = self.newline + lead
            comma = "," if index < len(self.members) - 1 else ""
            value = member.value.dump() if isinstance(member.value, Obj) else member.value
            out += lead + member.head + value + member.gap + comma + member.note
            open_comment = "//" in member.note
        tail = self.tail
        if open_comment and "\n" not in tail:
            tail = self.newline + tail
        return out + tail + "}"

    def add(self, key: str, value: object, depth: int) -> Member:
        """Append a member indented for depth and return it."""
        if not self.members:
            self.tail = self.newline + "  " * (depth - 1)
        member = Member(key, value, self.newline + "  " * depth)
        self.members.append(member)
        return member


def matched(pattern: "re.Pattern[str]", text: str, at: int) -> "re.Match[str]":
    """Return the match of pattern at a position of an already validated JSON text.

    Raises:
        ValueError: when the text does not hold what the pattern expects there.
    """
    found = pattern.match(text, at)
    if found is None:
        raise ValueError(f"unexpected text at position {at}")
    return found


def skip(text: str, at: int) -> int:
    """Return the position after the blanks and comments that start at a position."""
    return matched(TRIVIA, text, at).end()


def value_at(text: str, at: int, newline: str) -> tuple:
    """Return (value, end) of the valid JSON value that starts at a position."""
    if text[at] == "{":
        return object_at(text, at, newline)
    if text[at] == "[":
        end = skip(text, at + 1)
        while text[end] != "]":
            end = skip(text, value_at(text, end, newline)[1])
            if text[end] == ",":
                end = skip(text, end + 1)
        return text[at : end + 1], end + 1
    found = matched(STRING if text[at] == '"' else SCALAR, text, at)
    return found.group(0), found.end()


def object_at(text: str, at: int, newline: str) -> tuple:
    """Return (Obj, end) of the valid JSON object that starts at a position."""
    result = Obj([], newline=newline)
    at += 1
    while True:
        start = skip(text, at)
        if text[start] == "}":
            result.tail = text[at:start]
            return result, start + 1
        key = matched(STRING, text, start)
        begin = skip(text, skip(text, key.end()) + 1)
        value, end = value_at(text, begin, newline)
        member = Member(json.loads(key.group(0)), value, text[at:start], text[start:begin])
        result.members.append(member)
        after = skip(text, end)
        if text[after] == ",":
            member.gap = text[end:after]
            at = matched(SAME_LINE, text, after + 1).end()
            member.note = text[after + 1 : at]
        else:
            at = matched(SAME_LINE, text, end).end()
            member.note = text[end:at]


def shipped_rows(settings: dict) -> dict:
    """Return the settings lists as {"bash"|"read": {verdict: [pattern, ...]}}.

    Args:
        settings: the parsed Claude Code settings.

    Returns:
        dict: Bash(<cmd>:*) becomes "<cmd>*"; a read path also matches in every subfolder.
    """
    rows: dict = {tool: {verdict: [] for verdict in VERDICTS} for tool in ("bash", "read")}
    for verdict in VERDICTS:
        for entry in settings.get("permissions", {}).get(verdict, []):
            if found := BASH_ENTRY.match(entry):
                suffix = "*" if found.group("prefix") else ""
                rows["bash"][verdict].append(found.group("cmd") + suffix)
            elif found := READ_ENTRY.match(entry):
                path = found.group("path")
                rows["read"][verdict] += [path, f"*/{path}"]
    return {
        tool: {verdict: list(dict.fromkeys(names)) for verdict, names in lists.items()}
        for tool, lists in rows.items()
    }


def agent_rules(shipped: dict, role: dict) -> list:
    """Combine one tool's settings lists with the rows of a role.

    Args:
        shipped: {verdict: [pattern, ...]} of the settings.
        role: {pattern: verdict} of the agent, in order.

    Returns:
        list: (pattern, verdict) pairs in the order OpenCode needs, where the last match wins.
    """
    listed = {name: verdict for verdict in VERDICTS for name in shipped[verdict]}
    out = {name: "allow" for name in shipped["allow"] if name not in role}
    for name, verdict in role.items():
        out[name] = max(verdict, listed.get(name, "allow"), key=VERDICTS.index)
    closed = [name for name, verdict in role.items() if verdict == "deny"]
    for name in shipped["ask"]:
        if name not in role and not any(fnmatchcase(name, other) for other in closed):
            out[name] = "ask"
    for name in shipped["deny"]:
        out.pop(name, None)
        out[name] = "deny"
    return list(out.items())


def agent_block(settings: dict, role_text: str) -> str:
    """Return the YAML lines of the permission entries of one agent.

    Args:
        settings: the parsed Claude Code settings.
        role_text: one "<verdict> <pattern>" line per rule of the role; empty for an agent
            without a shell.

    Returns:
        str: the "bash:" block (only with role rows) and the "read:" block.
    """
    shipped = shipped_rows(settings)
    role = {}
    for line in role_text.splitlines():
        verdict, _, pattern = line.strip().partition(" ")
        if pattern:
            role[pattern] = verdict
    blocks = [("bash", agent_rules(shipped["bash"], role))] if role else []
    blocks.append(("read", agent_rules(shipped["read"], {})))
    lines = []
    for tool, rules in blocks:
        if rules:
            lines.append(f"  {tool}:")
            lines += [f"    {json.dumps(name)}: {verdict}" for name, verdict in rules]
    return "\n".join(lines)


def merged_members(section: Obj, shipped: dict, owned: dict) -> tuple:
    """Return (members, owned rows) of one tool once the suite rows are in place.

    The order is: allow rows of the suite, rows of the project, ask rows of the suite, project
    denials that an ask row would otherwise cancel, deny rows.

    Args:
        section: the rows the file has now.
        shipped: {verdict: [pattern, ...]} of the settings.
        owned: {pattern: verdict} that the suite added before.
    """
    ours, theirs = {}, []
    for member in section.members:
        if member.key in owned and member.scalar() == owned[member.key]:
            ours[member.key] = member
        else:
            theirs.append(member)
    taken = {member.key for member in theirs}
    denied = [m for m in theirs if m.scalar() == "deny"]
    added: dict = {}

    def row(name: str, verdict: str) -> Member:
        """Return the member of a suite row, reusing the one in the file, and record it."""
        member = ours.get(name) or Member(name, "")
        member.value = json.dumps(verdict)
        added[name] = verdict
        return member

    allows = [row(n, "allow") for n in shipped["allow"] if n not in taken]
    asked = [
        n
        for n in shipped["ask"]
        if n not in taken and not any(fnmatchcase(n, m.key) for m in denied)
    ]
    asks = [row(n, "ask") for n in asked]
    late = [m for m in denied if any(fnmatchcase(m.key, n) for n in [*asked, *shipped["deny"]])]
    denies = [row(n, "deny") for n in shipped["deny"] if n not in taken]
    denies += [
        row(n, "deny") for n, v in owned.items() if v == "deny" and n in ours and n not in added
    ]
    kept = [m for m in theirs if m not in late]
    return allows + kept + asks + late + denies, added


def permission_object(root: Obj) -> "Obj | None":
    """Return the permission object of the configuration, created when missing.

    A single verdict ("ask") becomes the {"*": "ask"} it stands for. None when the file has
    something else there.
    """
    member = root.get("permission") or root.add("permission", Obj([], newline=root.newline), 1)
    return as_object(member, 2)


def as_object(member: Member, depth: int) -> "Obj | None":
    """Return the value of a member as an object, turning a single verdict into {"*": it}."""
    if isinstance(member.value, Obj):
        return member.value
    verdict = member.scalar()
    if verdict not in VERDICTS:
        return None
    newline = "\n"
    section = Obj([], newline=newline)
    section.add("*", json.dumps(verdict), depth)
    member.value = section
    return section


def merge_permissions(root: Obj, shipped: dict, owned: dict) -> dict:
    """Put the suite rows into the configuration and return what the suite now owns.

    Args:
        root: the parsed configuration, changed in place.
        shipped: the lists of shipped_rows.
        owned: {tool: {pattern: verdict}} added before.
    """
    permission = permission_object(root)
    if permission is None:
        print("[opencode-merge] WARN: unknown 'permission' value; rows not added", file=sys.stderr)
        return owned
    catch_all = permission.get("*")
    mine = {}
    for tool in ("bash", "read"):
        member = permission.get(tool) or permission.add(tool, Obj([], newline=root.newline), 2)
        section = as_object(member, 3)
        if section is None:
            print(f"[opencode-merge] WARN: unknown '{tool}' permission; kept", file=sys.stderr)
            continue
        lists = dict(shipped[tool])
        if catch_all and catch_all.scalar() != "allow":
            lists["allow"] = []
            # why: with no "*" of its own, an ask row here would cancel the general denial
            if catch_all.scalar() == "deny" and not section.get("*"):
                lists["ask"] = []
        members, mine[tool] = merged_members(section, lists, owned.get(tool, {}))
        fresh = not section.members
        section.members = []
        for one in members:
            if not one.lead:
                one.lead = root.newline + "      "
            section.members.append(one)
        if fresh:
            section.tail = root.newline + "    "
        # why: OpenCode applies the last match, so a later "*" would cancel the rows of the tool
        if catch_all and permission.members.index(catch_all) > permission.members.index(member):
            permission.members.remove(member)
            permission.members.append(member)
    return mine


def model_slots(root: Obj) -> dict:
    """Return {name: (object, key)} of every place of the configuration that names a model."""
    slots = {"model": (root, "model"), "small_model": (root, "small_model")}
    agents = root.get("agent")
    if agents and isinstance(agents.value, Obj):
        for agent in agents.value.members:
            if isinstance(agent.value, Obj) and agent.value.get("model"):
                slots[f"agent.{agent.key}.model"] = (agent.value, "model")
    return slots


def merge_models(root: Obj, data_class: str, owned: dict) -> dict:
    """Send the gateway roles to the local model for regulated data, and undo it afterwards.

    Args:
        root: the parsed configuration, changed in place.
        data_class: regulated, internal, public or unset (unset changes nothing back).
        owned: {slot: previous model or None} of the models the suite replaced.

    Returns:
        dict: the replaced models that are still in place.
    """
    mine = dict(owned)
    for name, (holder, key) in model_slots(root).items():
        member = holder.get(key)
        current = member.scalar() if member else None
        if data_class == "regulated":
            if current == LOCAL:
                continue
            if current is not None and not str(current).startswith(ROLE):
                print(
                    f"[opencode-merge] WARN: regulated project, but '{name}' is {current}: "
                    "use a local or paid no-training model",
                    file=sys.stderr,
                )
                continue
            mine[name] = current
            member = member or holder.add(key, "", 1)
            member.value = json.dumps(LOCAL)
        elif data_class != "unset" and name in mine:
            previous = mine.pop(name)
            if current != LOCAL:
                continue
            if previous is None:
                holder.members.remove(member)
            else:
                member.value = json.dumps(previous)
    return mine


def merge(settings: dict, text: str, owned: dict, data_class: str) -> tuple:
    """Return (new text, new owned record) of an opencode.json.

    Args:
        settings: the parsed Claude Code settings.
        text: the current content, without BOM.
        owned: what the suite added before.
        data_class: regulated, internal, public or unset.

    Raises:
        ValueError: when the content is not a JSON object.
    """
    if not isinstance(plain(text), dict):
        raise ValueError("not a JSON object")
    newline = "\r\n" if "\r\n" in text else "\n"
    start = skip(text, 0)
    root, end = object_at(text, start, newline)
    mine = merge_permissions(root, shipped_rows(settings), owned.get("permission", {}))
    models = merge_models(root, data_class, owned.get("models", {}))
    return text[:start] + root.dump() + text[end:], {"permission": mine, "models": models}


def data_class_of(path: Path) -> str:
    """Return the data class that AGENTS.md declares, 'unset' when it declares none."""
    if not path.is_file():
        return "unset"
    text = path.read_text(encoding="utf-8", errors="replace")
    line = re.search(r"Data class[*_`]*\s*:[*_`\s]*(regulated|internal|public)\b", text, re.I)
    return line.group(1).lower() if line else "unset"


def merge_file(settings: dict, dest: Path, record: Path, data_class: str) -> None:
    """Merge the settings into the file at dest; leave it untouched when it cannot be read."""
    try:
        raw = dest.read_bytes().decode("utf-8")
        owned = json.loads(record.read_text(encoding="utf-8")) if record.is_file() else {}
        bom = BOM if raw.startswith(BOM) else ""
        text, mine = merge(settings, raw.removeprefix(BOM), owned, data_class)
        plain(text)
    except (OSError, ValueError) as exc:
        print(f"[opencode-merge] WARN {dest}: not read ({exc}); left as it is", file=sys.stderr)
        return
    if bom + text != raw:
        dest.write_bytes((bom + text).encode("utf-8"))
    record.parent.mkdir(parents=True, exist_ok=True)
    record.write_text(json.dumps(mine, indent=2) + "\n", encoding="utf-8")


def main(argv: list) -> int:
    """Run the command of the command line; return the exit status."""
    command, args = (argv[1], argv[2:]) if len(argv) > 1 else ("", [])
    if command == "data-class" and len(args) == 1:
        sys.stdout.write(data_class_of(Path(args[0])))
        return 0
    if (command, len(args)) not in (("merge", 4), ("agent", 1)):
        print(__doc__, file=sys.stderr)
        return 1
    try:
        settings = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"[opencode-merge] unreadable settings: {exc}", file=sys.stderr)
        return 1
    if command == "agent":
        # why: a CR at the end of a line would become part of the YAML value on Windows
        sys.stdout.reconfigure(newline="\n")  # type: ignore[union-attr]
        print(agent_block(settings, sys.stdin.read()))
        return 0
    merge_file(settings, Path(args[1]), Path(args[2]), args[3])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
