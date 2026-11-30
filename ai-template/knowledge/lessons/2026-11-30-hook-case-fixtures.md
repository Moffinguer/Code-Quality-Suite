---
date: 2026-11-30
applies_to: [shell, git, hooks, tests]
source: 8.0.0 waves 2-3 integration (hook test cases)
---

Context: hook test cases in one shell runner (tests/hooks/run.sh) that create throwaway
repositories, commits and pushes to exercise pre-commit and pre-push hooks.
What happened: earlier cases install the suite into their fixture repositories, so a later
case's throwaway commits and pushes went through the real hooks and failed for reasons
unrelated to the case under test. A case that passed alone said little about the suite.
Why: fixtures were built with ordinary `git commit` and `git push`, which run the hooks
that the case is supposed to isolate, and the state left by earlier cases leaks into later
ones.
Do instead: build fixture commits with `git commit-tree` (no hook runs) or with valid
Conventional messages that carry the required `Files:` block; create tag fixtures that
satisfy the tag checks (VERSION file, a `## [x]` changelog section with its link definition,
the README badge); seed protected history with the existing helpers (for example
`plumb_commit` and `case_push_merge_flow`); and run the full test suite, not only the new case.
Enforce: no. Test-review rule for the hook suite: a case is accepted only after a full run.
