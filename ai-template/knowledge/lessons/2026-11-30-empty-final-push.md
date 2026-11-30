---
date: 2026-11-30
applies_to: [git, pre-push, branch-model]
source: 8.0.0 waves 2-3 integration (pushing an old final branch)
---

Context: pushing a final branch whose range is old and empty, after its parent moved on.
What happened: the push pulled every file of the old range through pre-push verification, and
old baseline findings refused the push, even though the branch added nothing.
Why: the pre-push verification checks the full range being pushed, not only the new commits.
Do instead: delete the empty final branch and recreate it at the new parent, then push. A new ref
that points at a commit already on origin verifies nothing.
Enforce: no. Handle it as a documented branch procedure (see the branch-workflow skill).
