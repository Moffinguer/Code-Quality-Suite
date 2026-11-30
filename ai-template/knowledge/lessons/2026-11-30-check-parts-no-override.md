---
date: 2026-11-30
applies_to: [shell, flow-checks, hooks]
source: 8.0.0 waves 2-3 integration (flow-check parts)
---

Context: flow-check parts, one file per check and part (scripts/flow-check/<check>-<part>.sh),
sourced by the pre-push stage together with a shared library (scripts/flow-check-lib.sh).
What happened: a part redefined a shared function at source time. Because the pre-push stage
sources every check file, the override changed the behaviour of every check, not only its own.
Why: shell functions share one global namespace; the last definition sourced wins.
Do instead: never redefine a shared function in a check part. Extend behaviour through the
explicit hook functions the library calls (for example `fc_messages_external`) and through the
shared helpers in the library (for example `fc_notice`, `fc_weekly`). Add a new helper to the
library rather than patching an existing one from a part.
Enforce: proposed lint rule: fail when a check part defines a function whose name is already
defined in the shared library.
