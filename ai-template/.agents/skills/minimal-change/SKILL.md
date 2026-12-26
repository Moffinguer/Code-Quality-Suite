---
name: minimal-change
description: "Use whenever code or documentation is edited: touch only what the task needs, with no refactors, reformatting or renames that were not requested."
---

# Minimal change

Each commit does one thing and its diff can be read in a minute.

## What to touch

- Only the files and lines the requested task needs.
- No refactors, reformatting, import reordering or clean-ups on the way.
- Do not rename or move what was not requested, even if it looks better.
- A behaviour change and a style change go in separate commits.

## How much new code to write

Before writing code, stop at the first step that solves the task:

1. Is it needed at all? 2. Does the project already have it? 3. The standard library?
2. The platform or framework? 5. A dependency already installed? 6. A single line?
3. Only then, the smallest code that works.

Never save on validation, error handling, security or accessibility.

## What to do with what is out of scope

If you see something that could be better, or a bug that is not the task:

1. Do not change it in this commit.
2. Note it: a bug goes in `dev_documents/KNOWN-BUGS.md`; an improvement goes in the version queue (pending work).
3. Carry on with your task.

## How to check before committing

1. `git diff --stat`: do only the planned files appear? If an extra one is there, remove its changes with `git restore <file>` (only if they are yours and not intended).
2. `git diff`: review each hunk and ask whether the task requires it. If not, remove it.
3. `git diff --check`: no trailing spaces and no line-ending changes that were not requested.
4. If the diff does not fit in a one-minute read, split the work into atomic commits.

## Example

Task: "validate the NIF when creating users".

Good: a diff of 6 lines.

```diff
+    if (!validateNif(nif)) {
+        throw new IllegalArgumentException("invalid NIF");
+    }
```

Bad: the same block, plus a "reorder imports", a rename of `tmp` to `nifTemporal` and a 40-line reformat of the file. Those changes go in another commit or are noted; never in this one.

## Before declaring the task done

Summarise the change in a few lines, so the human can read it quickly. If you are unsure about the scope, ask before touching more.
