---
date: 2026-11-30
applies_to: [git, worktree, docs]
source: 8.0.0 waves 2-3 integration (developer worktrees)
---

Context: specs and plans kept under a git-ignored folder (docs/<version>/) in the main checkout.
What happened: an agent working in a worktree could not find the spec and plan, because ignored
folders are not copied into a new worktree.
Why: `git worktree add` checks out tracked files only.
Do instead: give every agent working in a worktree the absolute path of the spec and plan in the
main checkout, and state that those files are read-only for it unless the task says otherwise.
Enforce: proposed AGENTS.md line for the lead's delegation prompt: "pass absolute paths of
ignored docs".
