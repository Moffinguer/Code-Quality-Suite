# Roadmap

Ideas and goals for the suite. They are not tied to a version; planned work lives in each
version's spec and the changelog records what shipped.

## Branch model and releases

- Temporary branch cleanup: `git integra` deletes finals at once; `git release` audits the tree.
- `FEAT_` and `BUG_` branches outside the version trees, gathered into a version on demand.
- HOTFIX, REPRO and BACKPORT branches (decide the main-branch policy first).
- Discuss new branch types: snapshot, beta, experimental.
- Overlap detector `git solape`, if it is not built yet.
- Extra Conventional Commit types beyond the current set.
- Forge integration (set aside 2026-12-21 as overkill for now): issues, milestones and Projects per OT and feature, on top of the 8.0.0 forge layer; research and MVP in [docs/research/forge-github.md](docs/research/forge-github.md).
- Hybrid flow (`branches.flow: hybrid`), after the 7.1.1, 7.2.1 and 8.0.0 versions in flight are integrated: squash only the leaves (each task final is one commit) and cross every boundary to its ORIGINAL with `merge --no-ff` (module, OT, version, develop), so the graph shows where every change came from even after the branches are deleted, and `git log --first-parent` lists one entry per component, OT or version; tags mark when a version reached develop and main. Needs `git integra`, `git publicar`, `git release` and the FG4/G1 checks adapted.
- Real Maven repository trial of the release flow: `pom.xml` version and the merge driver.

## Quality gate

- Test battery in the hooks (`.quality-tests`): fast set on pre-push, full run in CI.
- Baseline cleanup of the findings the gate already reports on old code.
- Other temp-copy tools in check mode.
- Formatters for JSP and PL/SQL when a reliable one exists.
- Engine: `detect_language` skips files whose language is already detected.
- Pilot: one branch per language that rewrites linter and formatter configs from community ones.
- Pilot: BUG_ branches for open known bugs.
- Deferred work: `refactor_tests` and `format_branch`.
- Retrospective: novelty, gaps, more quality levels, own tools and parsers.

## AI and agents

- Parallel agents and prompt engineering.
- Agent support beyond Claude Code: OpenCode, other models, the gateway and the AI-stack DB.
- AI layer ([docs/AI-SETUP.md](docs/AI-SETUP.md)): feed client notifications into the inbox.
- Skills that read the knowledge inbox once it is fed.
- LangGraph flywheel [step 4](docs/KNOWLEDGE-FLYWHEEL.md): triage, worker, gate, lessons.
- Micro-task orchestration: the lead plans atomic tasks for cheap agents, one test run per batch.
- Agent hierarchy by change risk, with paid models only at the top levels.
- A model catalog in a database, so models are defined and reordered without editing YAML.
- Every session of the AI setup uses the ponytail and caveman plugins.
- Plugins that call models from other platforms, to improve performance and cost.
- A project-memory tool or plugin so agents keep the project state across sessions.
- A Claude-integrated tool or plugin that converts every shared file to Markdown.

## Forge and CI

- Rulesets and remote hook checks on the server side.
- Forge integration, GitHub first: one provider module per forge; unknown hosts stay off.
- Project view per version, an issue per feature branch, a milestone per version.
- Research the GitHub API limits first.
- Server-side checks of the branch model and repository files in Azure DevOps pipelines.

## Platforms and install

- Full Linux, Windows and macOS support.
- Central config folder per machine, symlinked into each repo (copy if symlinks are blocked).
- Windows 11 install per [INSTALL.md](INSTALL.md): check whether hooks become symlinks or stubs.
- Image cleanup that keeps the images in use; `rules_upgrade` runs it.
- Pin the `sha256` of every download once the first real build prints them.

## Documentation

- Changelog writer chain: DOCS writes the changelog.
- Full user manual.
