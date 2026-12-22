---
name: visual-report
description: Use at the end of a wave, at the end of a version, or when the human asks to see the status. Shows, in one compact visual, the tests prepared, the functions defined and the general strategy.
---

# Visual report

When a wave ends, a version ends, or the human asks to see the status, present a single compact
visual. The text goes outside the visual and is short (see `concise-output`).

## What the visual shows

1. Tests prepared: new hook and unit cases, with their count (e.g. `hooks: 12 cases, unit: 34`).
2. Functions defined, grouped by prefix (`fc_*`, `forge_*`, `publish_*`...), with a count per group.
3. General strategy as a flow: queue -> branches -> agents -> battery -> integra -> release.

## How to get the data

Use the base and the tip of the wave (`<base>` and `<tip>`). Do not touch the working tree:

- New tests: `git diff --name-only --diff-filter=A <base> <tip> -- tests`
- New functions: `git diff <base> <tip>` and search for added lines:
  - shell: `grep -E '^\+[a-z_][a-z0-9_]*\(\) \{'`
  - Python: `grep -E '^\+def '`
  Group by the prefix before the first `_`.
- Count with `wc -l` or `sort | uniq -c`, never by hand.

## Format

- A table or an inline diagram in the chat: one section per point, each with its figures.
- If the client has a page or artifact for visuals, use it and give the link in one line.
- One visual per report. Do not repeat it at every step.
- No emojis. Full branch names when they identify the wave.

## Rules

- Read-only: it creates no branches, commits or report files.
- If a piece of data cannot be obtained (base or tip missing), say so in one line. Do not invent figures.
- The figures are the ones git returns, not estimates.
- At the end, the quick-read summary only if there is a doubt or a pending decision for the human.
