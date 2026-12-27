---
name: readable-commands
description: "Use always, in every session and every agent that runs a command: the description and the command itself must be readable, so the human understands at once what is going to happen and why."
---

# Readable commands

The human reads the description and the command before trusting them. Both must be clear.

## Description of a command

- Write it in the language the human chats in.
- Say what it does, on what, and why it is needed.
- Plain words: no flags, no repeated paths, no vague text such as "check state".
- If it changes, deletes or sends something, say that first.

## The command

- One purpose per command; one step per line.
- Whole words for variable names.
- Long options when they exist: `--quiet` instead of `-q`.
- No chains of unrelated steps and no clever one-liners.
- No long inline scripts or heredocs: write a script file with a clear name and a header comment,
  and run it.
- A task with several steps is split into several commands, unless they must run together.

## When the human has to approve or run it

Before the command, one line saying what will happen and what cannot be undone.

## Examples

Description:

- Bad: `Check state (git status -sb in /srv/shop)`
- Good: `List the files changed in the shop project, to see what the next commit will include`

Command:

```bash
# Bad: three unrelated steps in one line, short names and options
d=build; rm -rf $d && git fetch -q && grep -rn TODO src | wc -l

# Good: the step that deletes, alone, after a description that says so
build_folder="build"
rm --recursive --force "$build_folder"
```

## Safety comes first

Readability never justifies getting around a denied command: not with another tool, a script file
or a wrapper. If it is refused, stop and tell the human.
