---
name: shared-base
description: Use when planning or splitting work across branches where some depend on others: a stable skeleton carried with cherry-pick.
---

# Shared base across branches

If a feature waits for X, do not wait: build a stable skeleton and carry it with
`git cherry-pick -x` to every branch that needs it. That way all agents work at the same time
and the final integration is minimal.

## When to apply it

- Two or more final branches touch the same interface, file or fixture, and one depends on the other.
- An agent would stay stopped until another branch finishes.
- Do not use it if the dependency is only pending logic: wait, or split the task.

## How to design the skeleton

- Stable: only what will not change (interfaces, signatures, file structure).
- Minimal: stubs with their doc comment, fixtures and shared helpers.
- No logic that may change: if in doubt, leave it out.
- Atomic commit, ASCII Conventional Commits message, a single commit.

## Where it lives

- Option A: its own final branch, integrated first into the ORIGINAL; the others sync with it.
- Option B: one commit in the feature branch that leads; the others receive it by cherry-pick.
- Choose A if several sibling branches use it; B if only one defines it.

## How to carry it

- `git cherry-pick -x <sha>` in each final branch that needs it (`-x` keeps the origin).
- Never `git merge` between final branches.
- Done by the lead, or by an agent only with explicit instruction from the lead.
- Never on an ORIGINAL: there, only `git integra` moves things.

## When integrating

- `git integra` rebases: the commit is identical (same patch), so it is skipped on its own.
- If someone modified it in their branch, the conflict is small and limited to those files.

## Telling the other agents

- `SendMessage` to each affected agent, or a line in its brief, with the sha and the source branch: "skeleton <sha> in <branch>: run `git cherry-pick -x <sha>` and carry on".
- The lead notes in the state file which branches already have it.

## Risks

- The skeleton changes too much: redo it in a new commit and carry it again; never rewrite the commit already distributed.
- Putting logic in the skeleton: it creates conflicts on integration. Keep it minimal.
- Forgetting a branch: check with `git log --grep "cherry picked from commit <sha>"`.
