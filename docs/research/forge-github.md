# 7.2.0 forge integration - GitHub research

Date: 2026-11-22. Sources are official docs; "(not verified)" marks claims the fetched page did
not confirm. REST base: <https://docs.github.com/en/rest>

## 1. Projects (v2)

- Not GraphQL only any more. GraphQL is the classic route
  (<https://docs.github.com/en/issues/planning-and-tracking-with-projects/automating-your-project/using-the-api-to-manage-projects>):
  `createProjectV2`, `updateProjectV2`, `addProjectV2ItemById`, `addProjectV2DraftIssue`,
  `updateProjectV2ItemFieldValue`, `deleteProjectV2Item`. Creating a project needs the owner node id.
  That page notes you cannot add and update an item in the same call.
- REST now covers fields, items and views:
  - Fields: `GET|POST /orgs/{org}/projectsV2/{n}/fields` and `/users/{username}/projectsV2/{n}/fields`
    (<https://docs.github.com/en/rest/projects/fields>). The docs for `data_type` are inconsistent.
  - Items: `POST .../projectsV2/{n}/items` with `type` = `Issue` or `PullRequest` and either `id` or
    `owner`+`repo`+`number`; `GET` items (filter `q`, `fields`, cursors, per_page <= 100);
    `PATCH .../items/{item_id}` sets field values (<https://docs.github.com/en/rest/projects/items>).
  - Views CAN be created by API: `POST /orgs/{org}/projectsV2/{n}/views` and
    `POST /users/{user_id}/projectsV2/{n}/views`; body `name` and `layout` (table|board|roadmap)
    required; optional `filter`, `visible_fields` (field ids), `sort_by`, `group_by`,
    `vertical_group_by` (<https://docs.github.com/en/rest/projects/views>). The user variant takes a
    numeric user id, the org variant the login. A view is a saved filter, not a container: a view per
    version = filter `milestone:"<version>"`. Grouping by the Milestone field via `group_by` needs the
    field id from the fields endpoint (not verified).
  - Creating the project itself: only GraphQL `createProjectV2` is documented; the fine-grained PAT
    permissions page lists no REST endpoint to create a project
    (<https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens>).
    Treat it as GraphQL, or a one-time manual step (store the project number in config).
- Token scopes (using-the-api page above): classic PAT or GitHub App installation token; `project`
  for read+write, `read:project` for read; `gh auth login --scopes "project"` (or `gh auth refresh -s
  project`). A GitHub App needs the Projects permission; linking a new project to a repo through
  `createProjectV2` also needs the repo `Contents` permission.
- Fine-grained PAT: org projects work through the organization permission "Projects" (write for
  items, fields, views). That page lists nothing for user-owned projects, so fine-grained PATs for
  user projects are unconfirmed (known long-standing gap, not verified here). Use a classic PAT or
  `gh` login for user projects.
- User vs org: both supported; REST path differs only in `orgs/{org}` vs `users/{username}`;
  GraphQL uses `organization(login:)` / `user(login:)`.
- One project can hold issues and PRs of many repos (items endpoint takes owner/repo/number).

## 2. Issues

- Create: `POST /repos/{owner}/{repo}/issues` (title, body, labels[], assignees[], milestone number)
  (<https://docs.github.com/en/rest/issues/issues>). Fine-grained permission: Issues write
  (permissions page above). Labels: `POST /repos/{owner}/{repo}/labels`
  (<https://docs.github.com/en/rest/issues/labels>). CLI: `gh issue create --title --body --label
  --milestone`, `gh label create`.
- Linking an issue to a branch:
  - UI: Development sidebar, up to ten issues per branch or PR, issue may be in another repo
    (<https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/linking-a-pull-request-to-an-issue>).
  - CLI: `gh issue develop <n> --base <branch> --name <new-branch> [--checkout] [--list]`
    (<https://cli.github.com/manual/gh_issue_develop>). Creates the branch from `--base` and links it;
    `--list` allows an "already linked?" check.
  - GraphQL: `createLinkedBranch` (input: issueId, oid = commit sha, name, repositoryId) exists in the
    schema and backs `gh issue develop`; the fetched reference index did not expand its page, so
    confirm at <https://docs.github.com/en/graphql/reference/mutations> (not verified here).
  - No REST endpoint links an EXISTING branch to an issue. Consequence: create the issue first and
    create the ORIGINAL through it (before `git np/nr` makes the branch), or fall back to a
    `Branch: <name>` line in the issue body and a manual Development link.
- PR to issue: keywords close/closes/closed, fix/fixes/fixed, resolve/resolves/resolved (colon and
  uppercase allowed, `owner/repo#n` cross-repo) act ONLY when the PR targets the default branch (same
  page). Our PRs target non-default branches, so auto-close will mostly not fire: the tool must close
  the issue itself (on `git integra` or release).
- Sub-issues: REST `POST /repos/{o}/{r}/issues/{n}/sub_issues` (`sub_issue_id` = issue id, not number;
  optional `replace_parent`), `GET .../parent`, `GET .../sub_issues`, `DELETE .../sub_issue`,
  `PATCH .../sub_issues/priority`; the sub-issue must share the parent's owner; rapid calls can hit
  secondary limits (<https://docs.github.com/en/rest/issues/sub-issues>). Max count/nesting is not on
  that page. Fit: OT issue = parent, feature issues = sub-issues.

## 3. Milestones

- REST: `POST /repos/{o}/{r}/milestones` (title required; `state` open|closed; `description`;
  `due_on` ISO 8601 `YYYY-MM-DDTHH:MM:SSZ`), `PATCH .../milestones/{number}` (all optional), `GET`
  list (state, sort due_on|completeness, per_page <= 100), `DELETE` (204)
  (<https://docs.github.com/en/rest/issues/milestones>). Create can return 422 on validation or when
  spammed. Fine-grained permission: Issues or Pull requests write (permissions page).
- Milestones are per repository (not org-wide): multi-repo OTs need one per repo.
- Assign issues with `milestone` (number) on create/update issue, or `gh issue edit --milestone`.
- Practical tips (not documented): titles are unique per repo (duplicate -> 422), so "ensure" =
  list + match by title; send `due_on` as `YYYY-MM-DDT12:00:00Z` to avoid the date shifting a day in
  other time zones. Close a milestone with `state=closed` on release.
- Views can filter by milestone, so (a) and (c) compose.

## 4. Limits, idempotency, offline

- Primary: PAT 5,000 req/h; App installation 5,000 up to 12,500 (15,000 Enterprise Cloud);
  `GITHUB_TOKEN` 1,000/h per repo
  (<https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api>).
  GraphQL: 5,000 points/h per user, node cap 500,000 per call, `first/last` 1..100, points about
  requests/100, min 1
  (<https://docs.github.com/en/graphql/overview/rate-limits-and-node-limits-for-the-graphql-api>).
- Secondary: 100 concurrent requests; GraphQL 2,000 pts/min, REST 900 pts/min (writes cost 5, reads
  1, GraphQL mutations 5); content creation about 80/min and 500/h; CPU caps. On a secondary limit
  honour `retry-after` / `x-ratelimit-reset`, else wait >= 1 min then back off; write serially;
  ignoring limits can get the integration banned (REST rate-limits page). An OT with 30 features is
  about 100 writes: fine with a 1 s pause between creations.
- Search API: 30 req/min authenticated, 1,000 results max, query <= 256 chars
  (<https://docs.github.com/en/rest/search/search#search-issues-and-pull-requests>). Search index lag
  is general knowledge (not on the page): never rely on search right after a create.
- Pagination: REST `per_page` <= 100 plus `Link` headers (`gh api --paginate`); project items use
  cursors (`before`/`after`).
- Idempotency (no idempotency-key header exists, so a retry after a timeout can duplicate):
  1. Local state file (git-ignored, e.g. `.git/cqs-forge.json`): version -> milestone number,
     feature branch -> issue number/id, project number, view id.
  2. Before any create, verify by direct GET on the stored id/number (strongly consistent).
  3. If state is lost: list milestones by title; list issues with `GET /repos/.../issues?labels=
     cqs:<ot>&state=all` and match the title (listing, not Search).
  4. Hidden body marker `<!-- cqs:feature=<branch> -->` to rebuild state.
  5. Re-check before retrying any POST.
- Offline: `gh` exits non-zero. Forge sync must never block git: queue intents in a local outbox
  (op + args, including the due date already typed) and replay on the next online run (`forge_sync`).

## 5. Auth for a CLI

- Prefer `gh` (<https://cli.github.com/manual/gh_api>): `gh api repos/o/r/milestones -f title=... -f
  due_on=...`, `gh api graphql -f query=...`, `--paginate`, `--jq`. Handles auth, host (`GH_HOST`),
  pagination and headers; token lives in the OS keyring (`gh auth login`), never in the repo.
  Headless: `GH_TOKEN` env var. Check with `gh auth status`; project scope: `gh auth refresh -s project`.
- Raw curl: needs `Authorization: Bearer`, `Accept: application/vnd.github+json`,
  `X-GitHub-Api-Version`; the token only from env or a credential helper, never a tracked file.
  Keep as fallback when `gh` is absent.
- PAT vs App: classic PAT = simplest, works for user projects, but tied to a person and coarse
  (`repo`, `project`). Fine-grained PAT = least privilege (Issues write, org Projects write) but
  user projects unconfirmed. GitHub App = bot identity, higher limits (up to 12,500/h), short-lived
  tokens, but registration and key management: overkill for the MVP.
  Recommendation: `gh` auth (scopes `repo`, `project`) for the MVP; document a fine-grained PAT for
  org projects; App as a later option.
- Data class rule (AGENTS.md rule 6): issue titles/bodies leave the machine; for `regulated`
  projects send only branch names and ids, never code or data excerpts.

## 6. Portability table

| Concept | GitHub | GitLab | Azure DevOps |
| --- | --- | --- | --- |
| Version bucket + due | Milestone (per repo, `due_on`) | Milestone (project/group, `due_date`) | Iteration path (start/finish dates) |
| Work item per feature | Issue | Issue (Epic at group level, Premium) | Work item (Feature / User Story) |
| Parent/child | Sub-issues (REST) | Epics / issue links | Parent-Child relation (native) |
| Board / grouped view | Projects v2 view (REST) | Issue board (lists by label/milestone) | Boards, Backlogs, Queries per iteration |
| Link to branch | `createLinkedBranch` / `gh issue develop`; keywords only on default branch | Create branch from issue; `Closes #n` on default branch | `AB#123` in branch/PR/commit; Development link |
| Auth CLI | `gh` | `glab` | `az devops` |
| Rate limit | 5,000/h + secondary | instance-configurable | TSTU throttling |

GitLab and Azure rows are from general knowledge, NOT fetched: verify at docs.gitlab.com and
learn.microsoft.com/azure/devops before those ports. Generic model:
Release(version, due) / Item(feature, branch, parent) / Board(version) / Link(item, branch).

## 7. Recommended MVP and provider interface

Feasibility: (a) view per version: YES through the REST views API (filter by milestone); the project
itself is GraphQL or manual, once. (b) issue per feature: YES; linking to the ORIGINAL is reliable
only when the branch is created from the issue; a pre-existing branch cannot be linked by API.
(c) milestone per version with due date: YES (REST); the always-ask prompt is local to the suite.

MVP scope (7.2.0):

1. Config in the personal `.quality-rules.json` (git-ignored): provider=github, owner, repo, optional
   project number. No token in config; use `gh auth`.
2. `git np` (OT created): ALWAYS ask the due date (YYYY-MM-DD, empty refused; non-interactive needs
   `--due`), `ensure_release(version, due)`; if the milestone exists without a due, PATCH it.
3. `git nr` (feature ORIGINAL): `ensure_item` (labels `cqs:<version>`, `cqs:<ot>`, milestone, parent
   = OT issue as sub-issue), then branch via the issue (linked) or `Branch:` line in the body.
4. `ensure_board(version)`: add issues/PRs to the project, create a table view `<version>` with
   filter `milestone:"<version>"`; warn and skip when no project is configured.
5. `git subir`: add the PR to the project; `git integra` closes the issue (`state=closed`,
   `state_reason=completed`) because keywords will not fire on non-default bases.
6. Local state plus outbox for idempotency and offline (section 4).
Out of MVP: project creation, cosmetic settings (d), GitHub App auth, custom fields, roadmap
layout, GHES.

Minimal provider interface (one file per forge, e.g. `scripts/forge/<provider>.sh`; ids on stdout,
exit 0 when already existing, 75 when queued offline):

```bash
forge_available                                   # CLI present and authenticated
forge_ensure_release <version> <due>              # milestone | iteration; prints id
forge_set_due        <version> <due>
forge_ensure_item    <feature> <branch> <release> [parent_id] [labels]   # issue | work item
forge_link_branch    <item_id> <branch>           # createLinkedBranch | body marker | AB# link
forge_ensure_board   <version>                    # project view | board | query; no-op if unsupported
forge_add_to_board   <item_or_pr_id> <version>
forge_register_pr    <pr_number> <item_id>
forge_close_item     <item_id> [reason]
forge_sync                                        # replay the outbox
```

Per-provider capability flags (`milestone,view_api,branch_link_new_only,sub_issues`) let the core
degrade gracefully when a forge lacks a feature.
