---
date: 2026-11-30
applies_to: [git, flow-checks, branch-model]
source: 8.0.0 waves 2-3 integration (protected branch checks)
---

Context: checks that judge the protected branches (develop and main) on push.
What happened: the checks failed on pushes that only adopted the model: the first push that
created develop or main, repositories that do not use the two-branch model, and non-squash
flows. A branch rule also missed refs deleted in the same atomic push, and did not know that
`<v>/RELEASE` replaces `<v>/ORIGINAL` (it is not a child of it).
Why: the checks compared against history that did not yet follow the rules, and they read one ref
at a time instead of the whole push.
Do instead: skip adoption, not change. Skip the first push that creates develop or main (that
history is the baseline), skip repositories without the two-branch model, and skip non-squash
flows. Judge the whole push, including refs deleted in it, and treat `<v>/RELEASE` as the
successor of `<v>/ORIGINAL`.
Enforce: proposed test cases: first push of develop, a repository without develop, a merge-flow
repository, and an atomic push that deletes a source ref and creates its successor.
