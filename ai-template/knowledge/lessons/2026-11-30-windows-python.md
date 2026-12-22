---
date: 2026-11-30
applies_to: [shell, windows, python]
source: 8.0.0 waves 2-3 integration (cross-platform scripts)
---

Context: shell scripts that call Python helpers and must run on Linux, macOS and Windows.
What happened: a script called `python3`, which does not exist on Windows, where the
interpreter is `python`.
Why: interpreter names differ by platform and install method.
Do instead: never call `python3` or `python` directly in shell code. Call a single resolver
function (in this suite: qs_python in scripts/qs-common.sh) that picks the first interpreter that
works on the current machine.
Enforce: proposed gate rule: flag direct `python3` calls in scripts/*.sh outside the resolver.
