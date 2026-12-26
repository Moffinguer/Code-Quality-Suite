---
name: which-branch
description: Use BEFORE creating any git branch, and whenever you doubt which command applies (new version, OT, task, bugfix, released bug, upgrade, docs, refactor, tests, format, spike, attempts, review, release, publish), in a repository with the code-quality-suite branch model. A decision table of case, branch, command, who runs it and where it ends.
---

# Which branch, which command

Find your case, check **Who**, run the command. Syntax and options: `git ayuda <cmd>` (skill
`git-commands`). Rules of the model: `branch-workflow`. Roles: `team-flow`.

`<v>` version, `<node>` a version or anything under it that has an `ORIGINAL`, `<task>` a final
branch. **human**: a person runs it; agents propose it and stop. **lead**: main session or a person.

## Start work

| Case | Branch | Command | Who | Where it ends |
| --- | --- | --- | --- | --- |
| New version | `<v>/ORIGINAL` | from `develop`: `git np patch` (`minor`, `major`, `<v>`) | human | version release, then `develop` |
| Work order (OT) | `<v>/<ot>/ORIGINAL` | from `<v>/ORIGINAL`: `git np <ot>` | lead, analyst | OT release |
| Requirement or group | `<node>/<name>/ORIGINAL` | from `<node>/ORIGINAL`: `git np <name>` | lead, analyst | `git integra` into `<node>/ORIGINAL` |
| A task | `<node>/<name>` | `git nr <name>`; in a worktree add `--from <node>/ORIGINAL` | lead, analyst | `git integra` into `<node>/ORIGINAL` |
| Whole tree at once | as planned | `git es -n`, then `git es` | lead, analyst | each branch as its row |
| A task that needs children | `<task>/ORIGINAL` | on `<task>`: `git convertir-padre`, then `git nr <name>` | lead (asks the human) | `git integra` into its parent |
| qa finds a bug in a task | `<task>/bugfix` | `git convertir-padre` (only if still final), then `git nr bugfix` | lead | `git integra` into `<task>/ORIGINAL` |
| Bug in a released version | a fix branch in a new patch version | `git np patch` from `develop`, `git nr <fix>`; on it **first** `git bug-conocido "<where>" "<symptom>"`, then fix | version: human; rest: lead | version release |

There is no HOTFIX branch type yet (planned in `ROADMAP.md`): use the patch version.

## Special branches (never made with `git np` / `git nr`)

| Case | Branch | Command | Who | Where it ends |
| --- | --- | --- | --- | --- |
| Upgrade versions or dependencies | `<v>/MIGRATION` | `git migracion` before any other branch of the version | human | `git integra` into `<v>/ORIGINAL`; blocks new branches until then |
| Documentation of the version | `<v>/DOCS` | `git docs` from any branch of the version | human | last, into `<v>/ORIGINAL` |
| Refactor | `<node>/REFACTOR` | on `<node>/ORIGINAL`: `git refactor` | lead, analyst (asks the human) | last, into `<node>/ORIGINAL` |
| Tests only | `<node>/TESTS` | on `<node>/ORIGINAL`: `git tests` | lead, qa | into `<node>/ORIGINAL` |
| Reformat | `<node>/FORMAT` | on `<node>/ORIGINAL`: `git formatear [paths]` | human | alone, into `<node>/ORIGINAL` |
| Exploration | `<node>/SPIKE` | on an OT or deeper `ORIGINAL`: `git spike` | anyone | never integrated |
| Keep commits of a spike | `<node>/<task>` | `git spike --llevar <spike-branch> <task>` | anyone | as a task |
| Several attempts of one task | `<task>/ATTEMPT-<n>` | `git intentos <task> <N>`, then `git elegir <task>` | lead; the human confirms the choice | the chosen one into `<task>/ORIGINAL` |
| Review proposals | `<node>/REVIEW-<leaf>` | `git revision <task>`; take them with `git revision --aplicar` | reviewer, author | never integrated |
| Code from an outside model | `<node>/QUARANTINE-<leaf>` | `git cuarentena <task>`; take with `git aceptar <commit>... --a <task>` | external-worker creates; lead or human accepts | never integrated |
| Local save point | `<node>/CHECKPOINT-<leaf>` | `git checkpoint "<message>"` | any agent | never pushed; deleted with its task |

`<leaf>` is the last segment of the task name. Never send `regulated` code or data to a
quarantine.

## Try and copy

| Case | Branch | Command | Who | Where it ends |
| --- | --- | --- | --- | --- |
| Try several branches together | `<node>/TESTING` | `git testing crear <branch...>`; keep its commits with `git testing repartir` | lead, analyst create | never merged |
| Test copy of a version (SNAPSHOT, rc) | `<copy>/ORIGINAL` | `git nv <copy> --from <branch>` | lead, analyst, when the human asks for the version | apart from the main tree |

## Move and close work

| Case | Command | Who | Result |
| --- | --- | --- | --- |
| Check overlap with other branches: start of a task, before review, before `git integra` | `git solape [branch]` | anyone | exit 1: shared files listed |
| Work in another folder at the same time | `git copia <task> [branch]` (`--lista`, `--borrar <task>`, `--persona on\|off`: skill `human-ai-modes`) | lead, or an agent leaving the main folder | `../<repo>-tasks/<task>` |
| Sync my branch | `git subir` | anyone, own branch | rebased (final) or merged (`ORIGINAL`) and pushed |
| Integrate a branch | from a copy, or the main folder with no person in it: `git integra -m "<subject>" -m "<why>"` | lead, analyst, after the human's OK | one squash commit in the parent `ORIGINAL` |
| Close an OT | `git release` inside the OT | human | `<v>/<ot>/RELEASE` |
| Close a version | `git changelog` (preview), `git release` on `<v>/ORIGINAL` | preview anyone; release human | `<v>/RELEASE` |
| Publish a version | `git publicar --version <v>` | human | one commit and a tag on `develop` |
| Move `main` | `git publicar --main [<tag>]` | human | `main` at a released tag |
| Combine prepared versions | `git combinar` | human | one `<v>/RELEASE` |
| Clean archived branches | `git limpiar-unmerged -n`, then without `-n` | lead (local), human (origin) | integrated `unmerged/` branches deleted |

## When nothing fits

Stop and ask the lead (agents) or the human (lead). Do not invent a branch name or a command,
and do not move branches by hand with plain git.

## Hard limits

- Human only: a new version, `git migracion`, `git docs`, `git formatear`, `git release`,
  `git publicar`, `git combinar`; the human also confirms every integration and `git elegir`.
- Never commit on an `ORIGINAL`, `RELEASE`, `develop` or `main`; never force-push them; never
  `--no-verify`.
- Developers never create branches for others and never integrate.
