# GitHub integration

This guide explains what the suite enforces on GitHub, what it only reports, how
to reproduce a red check on your machine, and what the human must do by hand. It covers this
repository; any project installed from `ai-template/` gets the same mechanism.

The suite stays forge-agnostic. GitHub is the first forge provider; the local hooks work without
it.

## What runs on GitHub

The workflow `.github/workflows/ci.yml` runs on every push, pull request, tag, deletion, weekly
schedule and manual dispatch. Of the deletions, only the one of a tag, `develop`, `main` or an
`*/ORIGINAL` branch runs jobs. It has these jobs:

- `plan`: computes the commit ranges and decides which checks apply. A push with no new commits
  ends here ("nothing new").
- `flow`: runs the branch, message, history, tag, special-branch and develop checks.
- `quality`: runs the quality gate in the Docker image, on the lines changed in the range (the
  weekly and the manual run also check whole files).
- `selftest`: runs the full test suite on the pushed code.
- `notify`: opens or comments an issue for a red run on `develop`, `main`, a release tag or the
  weekly run.

The required status checks are `ci / plan`, `ci / flow`, `ci / quality` and `ci / selftest`.
Their values are listed in `.github/repo-settings.json` (key `required_checks`).

The reusable `quality.yml` also runs the [slow checks](QUALITY-RULES.md#slow-checks) the
rules file enables. It neither runs tests nor builds, so there `coverage` and `java_bugs` end as "not
checked" unless the report and the classes are committed; run `scripts/slow-checks.sh` after your
tests in your own job.

### Platforms of selftest

The job `selftest` of `selftest.yml` joins two jobs, so the status check keeps its name.

| System | When | What runs |
| --- | --- | --- |
| Linux (`linux`) | on every `selftest` run, in three parts at once | unit tests, `gen.py --check`, the full hook suite |
| Windows, Git for Windows (`portable`) | weekly, on tags and by hand | unit tests, the cases of `tests/hooks/portable.list`, an install with `bootstrap.ps1` |
| macOS (`portable`) | weekly, on tags and by hand | `brew install bash` (bash 5 is needed), unit tests, the cases of `tests/hooks/portable.list` |

A branch push or a pull request skips `portable`, and `selftest` accepts the skip. A failure on
Windows or macOS turns `selftest` red. The Docker image is tested only on Linux: the hook cases use
a fake `docker` command and the tools installed on the runner.

The cases that do not run there are named in `portable.list` with the reason.

## Limits of what the suite enforces on GitHub

- github.com has no pre-receive hooks. Actions run after a push is accepted. They mark the run
  red; they never refuse the push. A bad commit on `ORIGINAL`, `develop` or `main` is fixed with a
  new commit.
- Only rulesets refuse a push on GitHub. Rulesets do not know `Files:` blocks, squash or TESTING
  branches. Secret scanning push protection is a separate GitHub feature, not a suite check.
- Rulesets cover branches and tags only. The hidden refs `refs/ot/<v>/<ot>` cannot be protected,
  and a push of them starts no Actions event. Their guards are the local `pre-push` hook and the
  weekly check.
- A ruleset that requires pull requests refuses every direct push except from a bypass actor. The
  bypass actor is the repository admin. Agents on this machine use the human's credentials, so
  the bypass is also available to agents. Claude Code permissions are not a security boundary.
- GitHub has no fast-forward merge button. Squash and rebase merges write a new commit with a new
  SHA. A direct push of the PR head to the base branch (bypass actor only) keeps the SHA and marks
  the PR as merged.
- A PR author cannot approve the PR. Required approvals stay at 0. The human's approval is the
  command `git publicar --version <v> --completar` (see the runbook).
- A required status check that never reports stays pending forever. The required jobs have no
  workflow-level `paths:` filter; they always run and decide inside.
- `schedule` and `delete` events run the workflow file of the default branch (`main`). The weekly
  check and the deletion checks start to work once `main` holds the workflows.
- Pull requests from forks get a read-only token and no secrets. No workflow uses
  `pull_request_target`.
- Logs of this public repository are public. No job prints environment values or local paths.
- A push event lists at most 2048 commits. The jobs use `git rev-list` on a full clone.

## Refuse or report, per check

Terms used below:

- **Refuse**: a local hook (`pre-commit`, `commit-msg` or `pre-push`) stops the commit or the push
  on your machine.
- **Ruleset**: GitHub refuses the push. Only the rulesets listed in `.github/repo-settings.json`
  do this.
- **Report**: the Actions run goes red after the push. A notice is shown but does not count as a
  finding.

| Check | Refused locally | Reported by Actions |
| --- | --- | --- |
| names | invalid or reserved branch name; a final branch behind its parent (bypass: `QUALITY_SKIP_PARENT_CHECK=1`); a `CHECKPOINT-*` branch on origin | the same; a `CHECKPOINT-*` creation is also refused by a ruleset |
| messages | Conventional Commits rules, `Files:` block, AI co-author lines (G4), `Generated with` lines, `fixup!`, `squash!`, `amend!` subjects on `ORIGINAL`, `develop` or `main` (G5) | the same, except: fork and bot PR commits give notices (G4 stays an error); a commit made in the GitHub web editor gives a notice (G6) |
| history | merges into an `ORIGINAL` branch, history rewrites, TESTING branch leaks | the same; a forced push to a shared ref; a squash whose `Squashed:` names a TESTING, SPIKE, REVIEW, QUARANTINE, CHECKPOINT or ATTEMPT branch |
| tags | release tag not annotated, wrong name, `VERSION`, `CHANGELOG.md` or badge not updated (TC1); moving or deleting a tag on origin (TC4); a `refs/tags/ot/*` tag, or moving or deleting `refs/ot/<v>/<ot>` (TC3); deleting `develop` or `main` (TC6); a `main` update that is not a fast-forward to a release-tagged `develop` commit or to the tag link on top of it (TC5, G2) | the same; a combined version that drops an absorbed tag or `## <v>` section (TC2); deleting `<F>/ORIGINAL` that has child branches (G7, notice) |
| develop | a `develop` commit that is not a release commit (`chore(release): <tag>`, optional `(#<n>)`, `Refs: <v>/RELEASE -> develop`), a bug-row commit or the commit that joins loose version tags without changing files (G1) | the same; a missing tag is pending on a `develop` event and an error in the weekly run; with delivery `pr`, a commit without a merged PR |
| specials | CHANGELOG or badge changed outside `DOCS` branches; special-branch path rules | the same; the FORMAT check runs in the image and is skipped with a notice when no image is available |
| gate | the quality gate on the staged files (`pre-commit`) | the gate on the files changed in the range; a full scan is report-only while `full-scan-blocking` is false |
| CI rules | nothing | a `.github/quality-rules.json` default weakened without a `why` key (G8, only when the file changed) |
| selftest | the test stage of `pre-push` | the full suite on the pushed code |

The weekly run (`flow.yml` with `weekly: true`, on the default branch) checks every first-parent
commit of `develop` and `main`, every release tag and every `refs/ot/*` ref. Findings listed in
`.github/history-baseline.json` (`{sha, check}` pairs) are notices; any other finding is an error.

## Check-to-hook table

The flow checks are one shared function per rule. The CI command is
`scripts/ci-flow-check.sh <check>`; the local hook calls the same function (`fc_<check>_local`)
for every pushed ref.

| Check (CI name) | Part file | Local entry | Runs in CI |
| --- | --- | --- | --- |
| `names` | `names.sh` | `pre-push`, `fc_names_local` | yes |
| `messages` | `messages.sh` | `commit-msg` | yes |
| `messages` | `messages-coauthor.sh` | `commit-msg`, `pre-push` (`fc_messages_coauthor_local`) | yes |
| `messages` | `messages-fork.sh` | none | yes (fork and bot PRs) |
| `history` | `history.sh` | `pre-push` (FG4 and TESTING guards in the hook itself; no `fc_history_local`) | yes |
| `tags` | `tags.sh` | `pre-push` tag stage, `fc_tags_local` | yes |
| `tags` | `tags-immutable.sh` | `pre-push`, `fc_tags_immutable_local` | yes |
| `tags` | `tags-refs.sh` | `pre-push`, `fc_tags_refs_local` | yes |
| `tags` | `tags-main.sh` | `pre-push`, `fc_tags_main_local` | yes |
| `tags` | `tags-trace.sh` | none | yes (weekly, combined versions) |
| `develop` | `develop.sh` | `pre-push`, `fc_develop_local` | yes |
| `develop` | `develop-pr.sh` | none | yes (delivery `pr`) |
| `specials` | `specials.sh` | `pre-commit` (special paths, `special_check_staged`) and `pre-push` (`fc_specials_local`) | yes |

## Delivery modes

The policy key `branches.delivery` decides how `git publicar` lands a release on `develop` and how
`main` moves. Values: `push`, `pr`, `auto`. The default is `auto`. This repository sets
`push` in `.github/quality-rules.json`.

| Mode | Release lands on `develop` | `main` moves |
| --- | --- | --- |
| `push` | one atomic push of `develop`, the tag and the removal of `<v>/RELEASE` | fast-forward push |
| `pr` | pull request `<v>/RELEASE -> develop`, completed by `--completar` | pull request `develop -> main`, fast-forward |
| `auto` | `pr` when the provider says the target branch requires a pull request, else `push` | same as the resolved mode |

How `auto` decides: the provider for origin's host must exist and `gh` must be logged in. A
read-only call decides whether a `pull_request` rule applies. An unknown host, no `gh`, no login
or an API error falls back to `push`, with one line that says so.

If a direct push is refused because the remote requires a pull request (GitHub `GH013`), the
resume state is kept and the message says to set `branches.delivery` to `pr` (`gh auth login`
is needed).

`git bug-conocido` with delivery `pr` delivers its `KNOWN_BUGS.md` row through a short-lived
`<version>/bug/<slug>-<sha7>` branch and a pull request.

## Release PR runbook

Steps for a release when `branches.delivery` is `pr`. Every step is run by the human: `git
publicar` is human only (GIT-COMMANDS, `Who:`), and `--completar` and `--main` are also denied to
agents by the permission lists (PG1).

1. Build the release commit and open the PR:

   ```bash
   git publicar --version <v>
   ```

   This creates the single `chore(release): <tag>` commit on `<v>/RELEASE` (on top of `develop`),
   creates the annotated tag locally (not pushed), pushes `<v>/RELEASE` with a lease from a fresh
   fetch, opens the PR `<v>/RELEASE -> develop` and records it in
   `git config qs.publish.<v>.pr`. `develop` does not move. The next command is printed.

2. Review the PR in the forge. Wait until the required checks (`ci / plan`, `ci / flow`,
   `ci / quality`, `ci / selftest`) are green. A squash by the provider may add `(#<n>)` to the
   subject, and this is accepted: `.github/repo-settings.json` sets `squash_merge_commit_title` to
   `COMMIT_OR_PR_TITLE`, the `develop` check (G1) allows the suffix, and `--completar` compares the
   tree, not the subject.

3. Land the release:

   ```bash
   git publicar --version <v> --completar
   ```

   A plain re-run of `git publicar --version <v>` also resumes. The command refuses when the PR is
   closed, when its head differs from the `<v>/RELEASE` tip, or when a required check is pending
   or red; nothing changes in that case. Then one of these paths runs:

   - (a) The PR head fast-forwards `develop`: one atomic push of `develop` and the tag. The
     provider marks the PR merged. `<v>/RELEASE` is deleted after the provider reports the merge.
   - (b) The push is refused because a pull request is required: the command stops and asks the
     human to merge the PR on the web (squash) and to repeat `--completar`, which goes on with (c).
   - (c) The PR is already merged: the merge commit must be in `develop` with the same tree as
     `<v>/RELEASE`; the local tag is moved onto it and pushed. CI (G1) checks that it has one
     parent and the release subject.

   A failed verification keeps `<v>/RELEASE`, the tag and the resume state, and prints the exact
   recovery command.

4. Move `main` (human only):

   ```bash
   git publicar --main [<tag>]
   git publicar --main [<tag>] --completar
   ```

   The target is a release-tagged commit on the first-parent history of `develop` (default: the
   newest), or the tag link on top of it. With delivery `pr`, `--main` opens the pull request `develop -> main` only when the
   `develop` tip is the tagged commit; `--completar` then pushes the fast-forward only. A
   non-fast-forward target is refused. `main` is never merged by squash or by merge commit; a
   refused fast-forward push needs the bypass actor.

To forget the publish state of a version, run `git publicar --reset --version <v>`.

## Fork and bot pull requests

- Pull requests from forks must target `develop`. Any other target is an error.
- Commit message and `Files:` findings on fork PRs are notices. AI co-author lines (G4) stay an
  error.
- Never merge a fork PR with the button.
- Adoption (human): run `git nr <task>` in the version tree, apply the PR as one commit with
  `git cherry-pick -n <base>..<head>`, and write one commit with a `Reviewed-by:` trailer and a
  `Co-authored-by:` trailer for the contributor. Close the PR with a link to the adopted commit.
- Dependabot branches (`dependabot/**`) pass the branch-name check through the `branches.allow`
  key (`^dependabot/`). They are handled like fork PRs. Dependabot updates GitHub Actions weekly
  and targets `develop`.

## Reproduce a red push locally

1. Open the red step of the `ci / flow` job. Its name is the check: `names`, `messages`,
   `history`, `tags`, `specials` or `develop`. The annotations give the file and the message.
2. Take `before` and `after` from the push event in the job log. Omit `--before` for a new ref.
3. Run the check on your branch:

   ```bash
   bash scripts/ci-flow-check.sh <check> --ref refs/heads/<branch> --before <sha> --after <sha>
   ```

   The default remote is `origin`; use `--remote <name>` for another one. The exit code is 0 when
   there is no finding, 1 when there is at least one, and 2 for a usage error or an unknown check.
   Each finding is one line: `<check>: <ref>: <message>; fix: <hint>`.

4. Fix the commit (for example, rewrite the message on your own branch and push again). Do not use
   `--no-verify` to get past a local refusal: the same rule runs on the server and turns the
   check red.

To see the annotation format used by Actions, set `QS_CI_FORMAT=github` before the command.

## Manual settings fallback (human only)

The GitHub settings are code: `.github/repo-settings.json`, applied by `scripts/gh-settings.sh`
(command `git configurar-github`). Only the human runs it. Agents are denied by their permissions.

- `git configurar-github --diff`: read-only; shows the differences between the JSON and GitHub.
  This is the default mode.
- `git configurar-github --apply`: changes only the differences; running it again changes nothing.
- `git configurar-github --apply --prune`: also deletes rulesets that are not in the JSON (for
  example an old `ot-tags` ruleset). `--prune` is accepted only with `--apply`.
- More options: `--repo owner/repo` (default: from the URL of `origin`), `--config file` (default:
  `.github/repo-settings.json` of the suite) and `-h` or `--help`.

The command refuses when `gh` is not logged in, when a token comes from a tracked file, and when
origin is not GitHub. It never stores a token. Run `--diff` first. Apply the settings only after
8.1.0 is on `develop`, because the `pr` rules need the publish path of 8.1.0.

If the command cannot run, apply the same values by hand in the repository settings on GitHub, with
`.github/repo-settings.json` as the list of values and names.
Every ruleset must give the repository admin role the bypass with `always`.

## [live] checklist for the human

These checks need the real repository and cannot run in the test suite. Tick each one after the
first real run and record the date.

- [ ] GJ8: a second Actions run restores the Buildx GHA cache; the fast path (nothing new) ends
  in under 1 minute.
- [ ] FJ8: a push made with `--no-verify` of a bad commit message to a scratch branch turns
  `ci / flow` red. Delete events and weekly runs are checked once `main` holds the workflows.
- [ ] RS10: after `git configurar-github --apply`, `--diff` reports no differences; a push of
  `x/CHECKPOINT-y` is refused; a force-push to a scratch `*/ORIGINAL` branch is refused; an update
  of a release tag is refused; with delivery `pr`, a direct push to `develop` by a non-bypass
  account is refused.
- [ ] ST5: the `selftest` job finishes in under 20 minutes with a warm tool cache.
- [ ] Squash: see which subject GitHub writes with `COMMIT_OR_PR_TITLE` when a release PR is merged.
- [ ] Manual settings: confirm the GitHub menu paths to apply `.github/repo-settings.json` by hand.
