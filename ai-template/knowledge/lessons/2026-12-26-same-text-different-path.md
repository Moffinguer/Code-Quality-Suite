---
date: 2026-12-26
applies_to: [bash, git, windows, macos]
source: tests that failed on one operating system only
---

Context: tests and hooks that compare paths or file contents across Linux, Windows and macOS.
What happened: texts that meant the same thing differed: a folder printed by git and by `pwd`, a
file with CRLF in the work tree and LF in git, a whole file checked and only its changed lines fixed.
Why: `/tmp` is a link on macOS and Git Bash, `core.autocrlf` is on by default on Windows, and
`grep` drops the CR there.
Do instead: compare folders with `-ef`, search CR with `grep -U`, and let check and fix use the same
comparison function.
Enforce: no.
