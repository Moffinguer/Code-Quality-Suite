# Roadmap

What comes after the current version, in order. The order and the contents of a version can change
until its spec is approved; the changelog records what shipped.

## 9.1.0: a faster gate with current tools

- ShellCheck in parallel and Gitleaks in one pass: 113 s to 26 s on 333 files in a prototype.
- Lint and format rules, and tool versions, brought up to date: a study of the catalogue first, then
  one branch per language, the languages in use before the rest.
- A formatter for JSP and PL/SQL, if that study finds a reliable one.
- The `sha256` of every download of the catalogue is pinned.
- `.quality-tests`: the fast tests on push, all of them in CI.
- Engine: `detect_languages` skips files whose language is already known.
- Last, the cleanup of the findings in old code (about 40 files), with the new rules.

## 9.2.0: branch types

- HOTFIX: born from `main`, closes a patch version and goes back to `main` and `develop`.
- BUG branches born from `develop`; REPRO to reproduce a defect; BACKPORT to take a fix to an older
  version.
- `snapshot`, `beta` and `experimental` branches.
- `FEAT_` and `BUG_` branches outside the version trees, gathered into a version on demand.
- `git solape`: warns when two open branches change the same file.
- The DOCS branch writes the changelog.
- More Conventional Commit types, if their study finds one worth adding.
- Trial of the release flow on a small Maven repository: `pom.xml` version and the merge driver.

## 9.3.0: agents

- One clone per task in `<repo>-tasks/`, with a number of agents that is a setting and can be changed
  from the chat; agents that touch the same file are told about each other.
- A model catalogue in a plain file that is easy to reorder, and a way to change the provider.
- Regulated data goes only to local models or to paid endpoints that do not train on it.
- Shorter instructions: the skills that only agents read, in a more compact language.
- Optional tools, off by default: Skylos (it only warns), Graphify, Archify diagrams.
- An optional local converter of shared files (PDF, Word) to Markdown.
- Client notifications reach `knowledge/` by themselves, and the skills read them from there.
- OpenCode and the model gateway at the same level as Claude Code.

## 10.0.0: hybrid flow

- `branches.flow: hybrid`: a finished task is one squash commit, and every level above it (module, OT,
  version, `develop`) joins with `merge --no-ff`. The graph then shows where each change came from
  after its branch is deleted, and `git log --first-parent` lists one entry per component. It needs
  `git integra`, `git release`, `git publicar` and the checks FG4 and G1 adapted.
- One command that combines the prepared versions and publishes them.

## Later

- LangGraph flywheel ([step 4](docs/KNOWLEDGE-FLYWHEEL.md)): triage, worker, gate, lessons.
- Study: more quality levels, and tools and parsers of our own.
- An experiment line in parallel with `develop` (`nightly`).
