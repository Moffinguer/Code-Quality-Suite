---
name: never-idle
description: Use when waiting for the quality gate, a long command or another agent. Do not stay idle: carry on with work that does not depend on the wait.
---

# Never idle

Waiting is not work. While something long runs, the agent moves on to another task.

## Rules

1. Long things (quality gate, full tests, build, another agent) are launched in the background.
2. While they run, carry on with a task that does not depend on their result.
3. If the next task depends on the result, do not stay idle. Pick one:
   - A sibling branch under the same parent. The lead creates it with `git nr <name> --from <ORIGINAL>`; the agent never creates branches.
   - A skeleton of the next step (see skill `shared-base`), later carried with `git cherry-pick -x`.
4. Review the result as soon as it signals it has finished. Do not poll: do not check the status in a loop or repeat `sleep`.
5. Note in memory what is in flight: command, branch, launch time and what depends on it. If the session is cut, the next one resumes from that note.
6. What is still in flight when the task closes is reported with its status; it is not taken for granted.

## Example

The quality gate for wave 2 takes about 35 minutes.

- Minute 0: `qs-run.sh` is launched in the background on the wave 2 files.
- Minute 0 to 35: meanwhile wave 3 is prepared (skeleton in a sibling branch, new tests, documentation that does not depend on wave 2).
- Memory: "in flight: qs-run wave 2 (launched 10:05); depends on it: integrating wave 2".
- Minute 35: the result notice arrives. The report is reviewed, findings are fixed, and the skeleton is carried with cherry-pick only if wave 2 came out clean.

## Checklist before stopping

- [ ] No long command is left unreviewed.
- [ ] What is still in flight is noted in memory.
- [ ] The work prepared meanwhile is in atomic commits and pushed.
