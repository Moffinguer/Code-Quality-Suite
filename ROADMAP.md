# Roadmap

What comes after the current version, in order. The order and the contents of a version can change
until its spec is approved; the changelog records what shipped.

## 9.1.0: a faster gate with current tools

- ShellCheck in parallel and Gitleaks in one pass: 113 s to 26 s on 333 files in a prototype.
- Lint and format rules, and tool versions, brought up to date: a study of the catalogue first, then
  one branch per language, the languages in use before the rest.
- Java: google-java-format 2 with its defaults, and an explicit list of PMD rules, so that a new PMD
  version never turns a rule on by itself. Perl: perltidy pinned from CPAN.
- PL/SQL: trial of SQLFluff as an optional formatter; its result is dropped when it changes more
  than spaces.
- The `sha256` of every download of the catalogue is pinned.
- `.quality-tests`: the fast tests on push, all of them in CI.
- A content that already passed with the same rules and the same image is not checked again.
- `typos`, `lizard` and `editorconfig-checker` are installed only when the level asks for them.
- One run folder per execution: two checks at the same time do not share files.
- A smaller Docker image, with layers shared between versions.
- Engine: `detect_languages` skips files whose language is already known.
- Then the cleanup of the findings in old code (about 40 files) with the new rules, and of its
  comments: no version references, and none that only repeats the code.
- Last, with the new times measured: decide whether a Rust helper is worth it.

## 9.2.0: branch types

- HOTFIX: born from `main`, closes a patch version and goes back to `main` and `develop`.
- BUG branches born from `develop`; REPRO to reproduce a defect; BACKPORT to take a fix to an older
  version.
- `snapshot`, `beta` and `experimental` branches.
- `FEAT_` and `BUG_` branches outside the version trees, gathered into a version on demand.
- `git solape`: warns when two open branches change the same file.
- The DOCS branch writes the changelog (`git changelog --escribir`).
- Two more commit types: `deps` and `security`.
- Trial of the release flow on a small Maven repository: `pom.xml` version and the merge driver.

## 9.3.0: agents

- One clone per task in `<repo>-tasks/`, so that several agents and a person work at the same time.
  The number of agents is a setting and can be changed from the chat; agents that touch the same
  file are told about each other.
- By default one agent uses the main folder. It moves to a clone when a person is going to work
  there, and it never touches a main folder that holds changes of somebody else.
- Hooks for the agents: they cannot weaken the quality rules nor run destructive commands.
- A model catalogue in a plain file that is easy to reorder, and a way to change the provider.
- Regulated data goes only to local models or to paid endpoints that do not train on it.
- Shorter instructions: the skills that only agents read, in a more compact language.
- Optional tools, off by default: Skylos (it only warns), Graphify, Archify diagrams.
- Trial of TokenEconomizer in one repository.
- An optional local converter of shared files (PDF, Word) to Markdown.
- Client notifications reach `knowledge/` by themselves, and the skills read them from there.
- OpenCode and the model gateway at the same level as Claude Code.

## 9.4.0: JSP formatter

- A formatter of our own, because no reliable one exists: it formats the HTML around the JSP blocks
  and checks that every block stays identical. Its spec comes first.

## 10.0.0: hybrid flow

- `branches.flow: hybrid`: a finished task is one squash commit, and every level above it (module, OT,
  version, `develop`) joins with `merge --no-ff`. The graph then shows where each change came from
  after its branch is deleted, and `git log --first-parent` lists one entry per component. It needs
  `git integra`, `git release`, `git publicar` and the checks FG4 and G1 adapted.
- One command that combines the prepared versions and publishes them.

## Later

After 10.0.0:

- LangGraph flywheel ([step 4](docs/KNOWLEDGE-FLYWHEEL.md)): triage, worker, gate, lessons.
- Study: more quality levels, and tools and parsers of our own.

On hold:

- An experiment line in parallel with `develop` (`nightly`).
