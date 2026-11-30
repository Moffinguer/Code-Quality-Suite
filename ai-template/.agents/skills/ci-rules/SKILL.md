---
name: ci-rules
description: Use when a project needs the tracked CI rules file for its forge (GitHub now, others later) - creates it from the template or adapts it to the project's root rules file, never weakening a default without a why key, and validates it with the policy validation the hooks use.
---

# CI rules file

The root `.quality-rules.json` is personal and git-ignored; CI (a clean clone) needs a tracked
file. Set `QS_RULES_FILE` to it in the pipeline. The file lives at the forge path below.

## Forges

| Forge | Tracked rules file | State |
| --- | --- | --- |
| GitHub | `.github/quality-rules.json` | supported (`templates/github.quality-rules.json`) |
| GitLab | `.gitlab/quality-rules.json` | later, no file created |
| Azure DevOps | `.azuredevops/quality-rules.json` | later, no file created |

## Steps

1. Copy the forge template to its path; if the file exists, edit it in place.
2. Read the root `.quality-rules.json` and carry over only the project-wide keys:
   `branches.flow`, `branches.model`, `branches.levels`, `branches.mainline`,
   `branches.protected`, `branches.special`, `commit.charset`, `commit.types`,
   `commit.subject_max`, `commit.files`. Never copy personal values (paths, user names,
   tool commands, `QUALITY_*` settings, anything that holds for one machine only).
3. Add the forge keys the template shows: `branches.allow` lists regexes of bot branches
   (GitHub: `^dependabot/`) that skip the branch-name rules; `branches.delivery` says how an
   integrated ORIGINAL reaches the forge: `auto` (pull request when the forge protects the
   branch, else push), `pr` (the template value) or `push`. the `main` key of the branches
   section (string, default `main`; exported as `QS_BR_MAIN`) names the production
   branch; `git publicar --main` and G2 move it. Set it only when it differs from `main`.
4. Never weaken a default (lower a level, set a check to `off` or `warn`, widen a list) unless a
   sibling `why` key in the same object gives the reason.
5. Run the drift check (G8): `python3 tools/ci-rules-drift.py [file]` (default
   `.github/quality-rules.json`; exit 0 clean, 1 findings, 2 unreadable). It flags a key weaker
   than the policy default (lower `level`, `enabled: false`, `warn`/`off`, longer
   `commit.subject_max`) with no sibling `why` or `<key>_why` text. Add the reason.
6. Validate with the same code the hooks use (`policy.validate` in `engine/policy.py`; it
   returns a list of messages, empty when valid) and fix every message.
7. Commit it alone: `ci(rules): add <forge> rules file`, ASCII, body says why each key differs
   from the defaults.

## Weekly baseline

`.github/history-baseline.json` lists known old history findings as `{sha, check}` pairs, so
CI fails only on new ones. `.github/workflows/ci.yml` on `schedule` calls `flow.yml` with
`weekly: true`, once for `branches.mainline` and once for the production branch. The weekly step
fetches all tags and `refs/ot/*` and sets `QS_FC_WEEKLY=1`, the only weekly signal (checks
read it through `fc_weekly`). `tools/flow-baseline.py` turns a finding whose commit (sha and
check) is listed in the baseline into a notice; any other finding stays an error. The verdict
never depends on the date. Add entries only for commits that already exist.

## Rules

- Keep the file small: only keys that differ from `policy.DEFAULTS` belong in it.
- Do not edit the template for one project: copy it, then adapt the copy.
- A forge marked "later" gets no file until its template exists.
