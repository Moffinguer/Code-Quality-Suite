# Git commands - the manual

Every command of the code-quality-suite workflow is a git alias. This page is the manual: what
each one does, when to use it, and who runs it. `git ayuda` prints it; `git ayuda <command>`
prints one command. AI agents get it as the `git-commands` skill.

**Who** says who runs a command: *anyone* (people and agents), *lead* (the main agent session or
a person), *human* (a person decides it; agents propose it and stop).

## 1. Once per machine: the only script you run by hand

```bash
bash /c/dev/code-quality-suite/git-integration/setup-global.sh
```

It defines the global aliases below (they work in any folder) and the variable `QS_SUITE` with
the suite folder (in `~/.bashrc` for Git Bash and, on Windows, for PowerShell and cmd too). Run it
again after moving the suite; `git actualizar-suite` runs it for you after an update.

## 2. Which command when

| I want to... | Command |
| --- | --- |
| start a new project in this folder | `git iniciar` |
| clone a project and set it up | `git clonar <url>` |
| set up a clone I already have | `git instalar` |
| add or refresh the AI agent files | `git ia` / `git ia --actualizar` |
| see this manual | `git ayuda [command]` |
| start the next version | `git np patch` (or `minor`, `major`, or `git np 6.22.7`) from `develop` |
| open a work order (OT) under a version | `git np <ot>` from `<version>/ORIGINAL` |
| start my task | `git nr <name>` from the OT's `ORIGINAL` |
| plan a whole tree at once | `git es` (stdin), `git es -n` to preview |
| give a final branch children | `git convertir-padre` |
| bring my branch up to date and push it | `git subir` |
| hand my finished branch to its parent (squash) | `git integra` |
| close an OT | `git release` inside the OT |
| try several branches together | `git testing crear <branch...>` |
| see where everything stands | `git arbol`, `git testing estado` |
| delete archived branches already in develop | `git limpiar-unmerged -n`, then without `-n` |
| check / repair the encoding of my changes | `git encoding` / `git encoding --fix` |
| document a bug found in a released version | `git bug-conocido "<where>" "<symptom>"` |
| a test copy of a version (SNAPSHOT, rc) | `git nv <version> --from <branch>` |
| see what a release will contain | `git changelog` |
| close a version (prepare the release for review) | `git release` on `<version>/ORIGINAL` |
| publish the reviewed release into `develop` | `git publicar` |
| finish a pull-request release (delivery `pr`) | `git publicar --version <v> --completar` (human) |
| move `main` to a released version | `git publicar --main [<tag>]` (human) |
| set up the GitHub repository settings | `git configurar-github` (human) |
| join several prepared releases into one | `git combinar` |
| create the missing standard files (README...) | `git repo-files` |
| update the suite on this machine | `git actualizar-suite` |

## 3. Branch model in one minute

```text
develop
└─ 6.22.6/ORIGINAL                   version (Semantic Versioning), always a parent
   └─ 6.22.6/188858/ORIGINAL         work order (OT: letters and digits, e.g. 188858 or ABC123)
      ├─ 6.22.6/188858/login         final branch: one task
      └─ 6.22.6/188858/bank/ORIGINAL a branch with children
         └─ 6.22.6/188858/bank/bugfix
```

- A branch with children ends in `ORIGINAL`; every other branch is final. `ORIGINAL` and `RELEASE`
  (and `TESTING`, under the squash flow) are reserved leaves, refused in any case (`original`).
- Final branches **rebase** onto their `ORIGINAL`; `ORIGINAL` branches **merge** their parent and
  are never rebased or force-pushed (others build on them). The one exception: `git integra`
  rebases a `<F>/ORIGINAL` onto its parent just before squashing it up.
- Commit messages: Conventional Commits, ASCII only, subject up to 50 characters:
  `feat(login): add certificate login`. Every commit lists the files it changes (`Files:`).

## 4. Global commands (any folder)

### git iniciar

- **Syntax:** `git iniciar [folder] [--sin-ia] [--remoto <url>]`
- **Does:** `git init` on `main` (if the folder is not a repository yet), an empty root commit
  (`chore: initial commit`) on `main`, `develop` at that commit, HEAD on `develop`; then the quality
  hooks and repository aliases, the base image, the standard repository files (README, CHANGELOG,
  VERSION...), the AI agent files (`git ia`) and the `.gitignore` block; `--remoto` adds `origin`.
  Its only commit is that empty root commit: it prints the next steps. A new rules file gets
  `branches.flow = squash`.
- **Use it when:** you start a project from an empty (or not yet versioned) folder.
- **Who:** human.

```bash
mkdir pokemon_test && cd pokemon_test
git iniciar
git add -A && git commit -m "chore: initial project skeleton"
```

### git clonar

- **Syntax:** `git clonar <url> [folder]`
- **Does:** clone + everything `git instalar` does.
- **Use it when:** you start working on an existing remote project.
- **Who:** human.

### git instalar

- **Syntax:** `git instalar [repo]`
- **Does:** in a clone you already have: hooks, aliases, `.gitattributes` block, the tools of the
  languages already in it (asks once for versions it cannot detect), the missing standard files,
  and the one-time migration of an existing `.quality-rules.json` (see [UPDATING.md](UPDATING.md)).
  Idempotent.
- **Use it when:** a clone without the hooks, or after `git actualizar-suite` reported a
  repository it could not re-point.
- **Who:** human.

### git ia

- **Syntax:** `git ia [--actualizar [--reenlazar] | --estado] [repo]`
- **Does:** adds the AI agent files: `AGENTS.md` (+ `CLAUDE.md`, `GEMINI.md`), skills in
  `.agents/skills` (copied to `.claude/skills`), Claude Code and OpenCode subagents, the hook that
  runs the gate after every agent edit, `knowledge/`. Writes the `.gitignore` block that keeps all
  of them **out of the repository** (also `.quality-rules.json`), and takes out of the index any
  of them already committed (they stay on disk; then commit). Existing files are kept;
  `--actualizar` rewrites the suite's own files (skills, subagents, this manual), merges the
  suite rows into `.claude/settings.json` (your own keys and rows stay). If the suite moved, it
  rewrites the folder of the suite's scripts in `AGENTS.md` and retires the old rows. It removes
  the folder left by a renamed skill, unless you edited it. It never touches anything else of
  `AGENTS.md`, nor `CLAUDE.md`, `opencode.json`, `knowledge/` or `dev_documents/`. It also adds
  the four `dev_documents/` templates (Requirements, Functional_Design, Technical_Design, Tests)
  when missing; filled documents are never overwritten, not even by `--actualizar`.
- **Shared home:** when `~/.code-quality-suite/shared` exists (built by `install.sh`, see
  below), each skill folder and each agent file is a **link** into it instead of a copy.
  - Items: one link per `.agents/skills/<skill>` folder, one per `.claude/agents/<f>.md` and one
    per `.opencode/agents/<f>.md` file. Never the whole folder, so your own skills and agents
    sit next to the suite's.
  - Link kind: symlink first; on Windows a folder falls back to a junction, and a file (agent) to
    a copy. `QS_LINK_MODE=symlink|junction|copy` forces one kind; a forced kind that fails leaves the
    item unlinked, with no fallback to another kind.
  - Linked files are read-only: editing one changes every repository that links it.
  - `.claude/skills/` is always a plain copy, made by `ai-sync.sh` from `.agents/skills`, because
    Claude Code reads only that folder.
- **Override:** a real file or folder where a link is expected is yours. `git ia` never
  overwrites it, not even with `--actualizar`. To take an item back, delete the override and run
  `git ia`.
- **`--estado`:** prints one line per item: `<state> <path>`, with state:
  - `link`: a symlink or a junction into the shared home (a junction is printed as `link` too);
  - `copy`: a plain copy identical to the shared item (no shared home in use, or a copy fallback);
  - `override`: a real file or folder that differs from the shared item; never touched;
  - `broken`: a link whose target no longer exists (the home moved or was deleted);
  - `missing`: an item of the shared home that the repository does not have.
  Without a shared home in use (`QS_SHARED=0`, or the home not built) it prints that every file is
  a plain copy, and lists only the broken links.
- **`--actualizar`:** links the `missing` and `broken` items, re-links `copy` items, and re-points
  a link that points to another home. Links and overrides stay as they are.
- **`--actualizar --reenlazar`:** also turns an **override** back into a link when it is an old
  copy you never edited: every file of it matches a version the shared history has shipped. An
  override that matches no shared version stays.
- **`QS_SHARED=0`:** every item is a plain copy, as before the shared home. Set it for one command
  (`QS_SHARED=0 git ia`), or for `install.sh` to skip building the home. There is no config key.
- **Use it when:** after `git iniciar`/`git clonar` on a machine with agents, after a suite
  update (`git actualizar-suite` runs `--actualizar` itself), when `--estado` shows `broken` or
  `missing`, or when agent files were committed.
- **Who:** human.

### git ayuda

- **Syntax:** `git ayuda [command]`
- **Does:** prints this manual, or the section of one command (`git ayuda limpiar-unmerged`).
- **Who:** anyone.

### git actualizar-suite

- **Syntax:** `git actualizar-suite [--status | --langs "java python" | --lazy | --yes]`
- **Pinned copy:** repositories are moved to the copy of the new version under `$QS_HOME/suite/`; for
  the suite's own repository run `install.sh --dev` instead (points at the checkout).
- **Does:** after unzipping a new suite version: removes every suite image, builds the new base,
  re-points every repository (hooks, aliases, AI files), runs the machine setup again, and applies
  the rules-file migration to each registered repository. The first commit in each repository
  reinstalls its tools. `--status` only reports.
- **Who:** human.

## 5. Branches

### git np

- **Syntax:** `git np <name> [--from <branch>]` (long: `git nueva-padre`)
- **Does:** a new **parent** branch. From `develop`: `<version>/ORIGINAL`, where `<version>` is a
  semver version or `patch` / `minor` / `major` (the next one after the highest tag, version tree
  or `VERSION`), with a first commit `chore(version): <version>` that writes `VERSION`, the
  `pom.xml` files and `package.json`. From `<F>/ORIGINAL`: `<F>/<name>/ORIGINAL` (an OT is ASCII
  letters and digits: `git np 188858` or `git np ABC123`). Reserved names are refused in any case:
  `ORIGINAL`, `RELEASE`, `TESTING`. Checks the new branch out.
- **Use it when:** starting a version (from `develop`), an OT, or a group of tasks that will have
  several final branches.
- **Who:** lead and analyst (a version: human only).

```bash
git checkout develop && git np patch      # 6.22.7/ORIGINAL
git np 188858                             # 6.22.7/188858/ORIGINAL
```

### git nr

- **Syntax:** `git nr <name> [--from <ORIGINAL>]` (long: `git nueva-final`)
- **Does:** a new **final** branch `<F>/<name>` from the current `ORIGINAL` (or `--from`).
- **Use it when:** starting one task. In an agent worktree (the `ORIGINAL` is checked out
  elsewhere) always pass `--from`.
- **Who:** lead and analyst; developers never (the lead creates their branch).

```bash
git nr login --from 6.22.7/188858/ORIGINAL
```

### git convertir-padre

- **Syntax:** `git convertir-padre [--yes]`
- **Does:** the current final branch `<F>/<x>` becomes `<F>/<x>/ORIGINAL` (on origin too: delete
  and push, after confirmation).
- **Use it when:** a task turns out to need sub-tasks.
- **Who:** lead (asks the human); developer, qa never (qa reports bugfix needs).

### git estructura / git es

- **Syntax:** `git es [file] [-n] [--push] [--convertir]` (tree on stdin)
- **Does:** creates every missing branch of a tree, each from its parent's tip; existing branches
  are only checked (`=`, with `N behind` when they need `git subir`); a new version gets its
  version commit. Validates everything before creating anything. `-n` shows the plan only.
- **Use it when:** planning an OT with several tasks at once, or copying a structure.
- **Who:** `-n` anyone; creating: lead and analyst (after the approved plan).

```bash
printf '6.22.7\n  188858\n    login\n    bank/\n      bugfix\n' | git es -n
```

### git nueva-version / git nv

- **Syntax:** `git nv <version> [--from <branch>] [--arbol-completo] [-n]`
- **Does:** a new version tree next to the others, starting at any branch, with its version
  commit; the branches below that branch are copied under the new version (same path below the
  version, their work kept, merged with their new parent). `--arbol-completo` copies the whole
  source tree.
- **Use it when:** a test or pre-release copy (`6.22.7-SNAPSHOT`, `6.22.7-rc.1`) that must live
  apart from the main tree.
- **Who:** lead and analyst (a version: human only).

### git promover

- **Syntax:** `git promover <ot> --version <v> [-n]` (alias `git promote`)
- **Does:** moves the nightly OT tree `nightly/<ot>/...` to `<v>/<ot>/...`: every branch is
  replayed on top of `<v>/ORIGINAL` (children on top of their moved parent, messages and authors
  kept), then ONE atomic push creates the new names and deletes the old ones (never a force
  push). Refused, with nothing changed, when the working tree is dirty, a branch of the tree is
  checked out, the target exists, `<v>/ORIGINAL` is missing or a commit conflicts (rebase it by
  hand inside nightly first). `-n` shows the plan only.
- **Use it when:** an experiment of the nightly line (`nightly/ORIGINAL`, see GIT-WORKFLOW) must
  reach `develop`: it travels through a version like any OT. `git release` / `git publicar`
  refuse on `nightly/...` and point here.
- **Who:** human or lead.

### git nightly

- **Syntax:** `git nightly [--crear | --cerrar | --descartar <ot>]`
- **Does:** the life cycle of the nightly line, one at a time. Without options (read-only): the
  `develop` commit the line was born from, its age, and each OT with its last commit and what is
  left to decide. `--crear` creates `nightly/ORIGINAL` from an up-to-date `develop` and publishes
  it; refused while any `nightly/...` branch exists, locally or on origin. `--descartar <ot>`
  keeps every branch of the OT as `unmerged/nightly/<ot>/...`, on origin too, in one atomic push.
  `--cerrar` deletes `nightly/ORIGINAL` locally and on origin; refused while an OT is undecided
  (it names them) or the line has commits that are not in `develop`.
- **Use it when:** starting a line of experiments, deciding what is left of it, or ending it.
  An OT goes into a version with `git promover`, or is dropped.
- **Who:** state and `--crear`: human or lead. `--descartar` and `--cerrar`: human only; they ask
  on the terminal, `--yes` does not answer, and they refuse without one.

### git arbol

- **Syntax:** `git arbol [prefix] [--limpiar [--yes]]`
- **Does:** the tree with parents (`+`), finals (`-`), commits pending to integrate, branches
  behind their parent, branches set aside (`~ unmerged/...`), and where you are. With
  `flow: squash` it reads the `Refs:`/`Squashed:` lines like `git integra`: an integrated branch
  shows `= integrated as <sha>`; TESTING (with its sources), the OT RELEASE and the version
  RELEASE are marked. `--limpiar` lists the integrated branches and deletes them locally and on
  origin after asking (`--yes` skips it); it keeps an ORIGINAL with pending children, any
  RELEASE, TESTING and a branch checked out in a worktree. A branch is deleted only when every
  copy (local and origin) is integrated (squash trailer, or an ancestor of its parent) into its
  parent on the same side; diverged copies and a squash not pushed yet (`git push origin
  <parent>`) are kept and reported. The origin copies go in one atomic push with a lease; the
  local copies are deleted only after it succeeded. Special branches carry a marker (`[docs]`,
  `[migration]`, `[refactor]`, `[format]`, `[tests]`, `[spike]`, `[attempt]`, `[review]`,
  `[quarantine]`, `[checkpoint]`, `[testing]`); an open MIGRATION is warned about (`MIGRATION
  open: nothing else can be created`).
- **Use it when:** before integrating or releasing; whenever you are lost.
- **Who:** anyone.

### Special branches (6.0.0)

Reserved names (case-insensitive; exact case in their own place): `DOCS` and `MIGRATION` under
the version, `REFACTOR`, `FORMAT`, `TESTS` and `SPIKE` under a node, `ATTEMPT-<n>` under a task,
`REVIEW-<task>`, `QUARANTINE-<task>` and `CHECKPOINT-<task>` next to the task. `git np`, `git nr`
and `git es` refuse them and name the command below; a type set to `false` in
`branches.special` frees its name. While a version has an open MIGRATION (local or only on
origin) nothing else can be created in it. The commands below are described when each arrives.

### git migracion

- **Syntax:** `git migracion [<version>]`
- **Does:** creates `<version>/MIGRATION` at `<version>/ORIGINAL` and checks it out. It goes first:
  while it is open, nothing else of the version can be created. `git np <version> --migracion` does
  the same when the version is created.
- **Use it when:** the version starts by raising a language, framework or dependency version.
- **Who:** human only.

### git docs

- **Syntax:** `git docs`
- **Does:** creates `<version>/DOCS` at `<version>/ORIGINAL` and checks it out. It accepts `docs` and
  `chore` commits on documentation files, and it is integrated last. There
  `git changelog --escribir` writes the changelog of the version.
- **Use it when:** the work of the version is in, and its documentation is left.
- **Who:** human only.

### git refactor

- **Syntax:** `git refactor`
- **Does:** on `<node>/ORIGINAL`, creates `<node>/REFACTOR` and checks it out. The gate runs at level
  `strict`; it does not accept `feat` nor `fix` commits.
- **Use it when:** the code of the node must be reordered without changing what it does.
- **Who:** lead and analyst; the human confirms it.

### git tests

- **Syntax:** `git tests`
- **Does:** on `<node>/ORIGINAL`, creates `<node>/TESTS` and checks it out. It accepts `test` and
  `chore` commits on test files.
- **Use it when:** only tests are added or changed.
- **Who:** lead and qa.

### git formatear

- **Syntax:** `git formatear [paths...]`
- **Does:** on `<node>/ORIGINAL`, creates `<node>/FORMAT` with one commit `style: format <scope>`: the
  output of the suite formatters over every file, or over the given ones. FORMAT is never rebased:
  after the ORIGINAL moves, run the command again.
- **Who:** human only.
- **Gate:** the commits and pushes of a FORMAT branch are judged on whole files
  (`QS_GATE_SCOPE=full`); other branches judge the changed lines only.

### git spike

- **Syntax:** `git spike`, `git spike --llevar <branch> <task>`
- **Does:** on the ORIGINAL of an OT or deeper, creates `<node>/SPIKE`: a throw-away exploration that
  is never integrated. `--llevar` takes the commits of a SPIKE branch to a new final `<node>/<task>`.
- **Who:** anyone.

### git intentos / git elegir

- **Syntax:** `git intentos <task> <N> [--yes]`, `git elegir <task>`
- **Does:** `intentos` turns the final `<task>` into a parent with N attempts (`ATTEMPT-1..N`), each in
  its own worktree. `elegir` compares them (gate, tests, size), proposes one and waits for a person;
  the chosen one lands on `<task>/ORIGINAL` as one squash commit and the attempts are deleted.
- **Who:** lead; the human confirms.

### git revision

- **Syntax:** `git revision <task>`, `git revision --aplicar [<commit>...] [<task>]`,
  `git revision --descartar [<task>]`
- **Does:** creates `<node>/REVIEW-<task>` at the tip of the task, where the reviewer commits
  proposals. `--aplicar` brings the chosen ones (or all) into the task; `--descartar` deletes the
  branch. It is never integrated.
- **Who:** reviewer, author.

### git cuarentena / git aceptar

- **Syntax:** `git cuarentena <task>`, `git cuarentena --borrar <task> [--yes]`,
  `git aceptar <commit>... --a <task>`
- **Does:** creates `<node>/QUARANTINE-<task>` for code of an outside model: every commit carries
  `Generated-by:` and passes the strict gate. `aceptar` brings the reviewed commits into the task with
  a `Reviewed-by:` trailer. Both refuse a repository with regulated data.
- **Who:** external-worker; lead or human.

### git checkpoint

- **Syntax:** `git checkpoint "<msg>"`, `git checkpoint --lista`, `git checkpoint --volver <n> [--force]`
- **Does:** saves the work tree as one more commit of the local `<node>/CHECKPOINT-<task>`; the current
  branch does not move and no hook runs. `--volver` makes the work tree equal to a point. Never
  pushed; deleted when the task is integrated.
- **Who:** any agent.

## 6. Sync and integrate

### git subir

- **Syntax:** `git subir`
- **Does:** final branch: rebase onto its `ORIGINAL` and push `--force-with-lease`. `ORIGINAL`:
  merge its remote and its parent when behind, push. Never rebases a shared branch. On a
  `<v>/RELEASE`: rebase onto `develop` and push `--force-with-lease`. Refused on a TESTING branch.
- **Use it when:** before integrating, after someone else integrated into your parent, or when a
  push says `behind its parent`. Use it instead of `git pull` after a rebase.
- **Who:** anyone (on their own branch).

### git integra

- **Syntax:** `git integra [-m "<subject>" [-m "<body>"]] [--force] [--keep] [--yes]`
- **Does:** (flow squash) final branch -> its `ORIGINAL`: rebased onto it, then **one squash
  commit**; the branch is then deleted locally and on origin, by default and without asking, in
  one atomic push of the `ORIGINAL` and the deletion (`--keep` keeps it).
  `<F>/ORIGINAL` -> its parent `ORIGINAL` once all its children are in (`--force` skips that
  check): rebased onto the parent, then squashed into it. Refused for an OT `ORIGINAL` and a
  `<v>/ORIGINAL`: use `git release`. Refused for a `<F>/ORIGINAL` checked out in another worktree.
  The message is generated (subject, body, `Commits:`, `Files:`, `Norms:`, `Refs:`, `Squashed:`);
  the subject becomes a line of `CHANGELOG.md`, so write it for the reader. Agents pass `-m`.
  (flow merge: the 4.x behaviour, `--no-ff` merge.)
  Refused before any change when `branches.flow` differs from the target's history, or when a
  linked worktree has a missing or generated rules file; pre-push refuses merge commits that
  integrate a child into an `ORIGINAL` under `flow: squash`. Each refusal prints the recovery.
- **Warning:** run it only from the main checkout, where the real `.quality-rules.json` is (a
  worktree may use the default `flow: merge` and create a merge commit). Check `"flow":` first and
  `git log -1 --format=%P <ORIGINAL>` (one parent) before pushing.
- **Use it when:** a task (or a whole OT) is finished, reviewed and passes the gate.
- **Who:** lead and analyst, after the human's OK (into an `ORIGINAL`). A version is not integrated into `develop` with it: use
  the release commands.

```bash
git checkout 6.22.7/188858/login && git integra -m "feat(login): add certificate login"
```

### git amend

- **Syntax:** `git amend [--no-edit] [-m "<subject>"]`
- **Does:** `git commit --amend` with `QS_AMEND=1`, so the hooks know it is an amend. The `Files:`
  block of the amended commit is recomputed against `HEAD^`. After it, the `post-commit` hook
  warns if the block does not match the files of the commit; it never rewrites anything.
- **Use it when:** you change the last commit. Fix a warning with `git amend --no-edit`.
- **Who:** anyone.

### git testing

- **Syntax:**
  - `git testing crear <branch...> [--nivel <F>] [--recrear [--force]]`
  - `git testing estado [<F>]`
  - `git testing repartir [<F>] [--map <commit>=<branch>]... [--on-applied skip|apply]`
- **Does:** TESTING is a throw-away branch `<F>/TESTING`, one per level, that tries several
  branches together. `crear` starts it at `<F>/ORIGINAL` and merges each source (any branch, in the
  given order), then makes the marker commit `chore(testing): create` with `Sources:` and
  `Testing-Create:`. The level is the one of the current branch unless `--nivel`. A conflict
  aborts and changes nothing. `--recrear` re-creates it from the current sources; it is refused
  while commits are not yet distributed, unless `--force`. `estado` lists the sources (and how
  many new commits each has since the creation) and the commits made on TESTING, each marked
  `applied in <branch>` when its change is already in a source. `repartir` moves each TESTING
  commit, oldest first, to a branch you pick from a numbered menu (the sources first; `o` another
  existing branch; `s` skip; `q` quit), by `cherry-pick -x` in a temporary worktree. Before
  applying it checks whether the change is already in the target (skipped by default). With
  `--map` there are no questions: unmapped commits are skipped. Nothing is pushed.
- **Guards.** TESTING is never merged, rebased or integrated: `git merge` into or from it,
  `git rebase` of it or onto it, `git integra` and `git subir` on it, and pushes of its commits to
  an `ORIGINAL` or `RELEASE` ref are refused with "TESTING is a sandbox: it cannot be merged,
  rebased or integrated. Move its new commits to their source branches with `git testing
  repartir`." Pushing it to its own name is allowed. The reserved leaf is `TESTING` under the
  squash flow only; under `flow = merge` the command refuses to run.
- **Use it when:** you want to build or test several branches together without merging them.
- **Who:** lead and analyst (create); anyone works in a TESTING sandbox.

```bash
git testing crear 6.22.7/188858/login 6.22.7/188858/menu
git testing repartir --map 3f2a1c9=6.22.7/188858/login
```

## 7. Releases

### git limpiar-unmerged

- **Syntax:** `git limpiar-unmerged [-n] [--yes]`
- **Does:** lists the archived branches (`unmerged/...`, `unmerged-<stamp>/...`, local or only on
  origin) with a state. `integrated`: a simulated merge with `develop` changes nothing but
  release files (`VERSION`, `CHANGELOG.md`, `CITATION.cff`, the README badge, pom/package.json
  version lines), so squashes count; or a published squash records the sha of its tip
  (`Commits:`, `Squashed:`, `Squashes:`), even if the merge conflicts (an equal subject does not
  count). `superseded by <ref>`: proved an ancestor of, or with the
  same content as, an integrated archived branch or a release tag. `pending`: anything else
  (lists its `M <file>` changes, a conflict or no merge base); never deleted. Deletes the
  integrated and superseded ones on origin (one atomic push with leases) and locally, printing
  `deleted <branch> (was <sha>)`; `git branch <branch> <sha>` restores one. A branch checked
  out in a worktree keeps its local copy.
- **Use it when:** after `git release` / `git publicar`, to tidy the archive.
- **Who:** lead. `-n` previews without fetching or changing anything; `--yes` skips the question.

### git changelog

- **Syntax:** `git changelog [tag] [--version <v>] [-o <file>]` and `git changelog --escribir`
- **Does:** without `--escribir`, a preview that changes nothing. On an OT branch it previews the OT release; on a version
  branch, `develop` or with `--version`, the version release. It shows what each branch brought,
  the `CHANGELOG.md` entry (Common Changelog), semver advice (a `feat` needs MINOR, a breaking
  change MAJOR), the recursive check of the tree and the plan.
- **`--escribir`:** only on `<v>/DOCS`, with every OT released. It writes the `## <v>` entry and the
  README badge in two commits. Running it again replaces the entry. A version published as a tag
  only, with no entry, gets the one its tag holds. `git release` keeps the reviewed entry and writes
  it only when it is missing.
- **Use it when:** before `git release`, and any time to see how a version stands.
- **Who:** anyone previews; `--escribir` is human only.

### git release

- **Syntax:** `git release [tag] [--version <v>] [--ot <v>/<ot>] [--yes] [--no-push]`
  and `git release --reset --version <v> [--yes]`
- **Does:**
  - **Inside `<v>/<ot>/...` (or `--ot`): the OT release.** Checks that every branch of the OT is
    integrated (others are set aside as `unmerged/<name>`); it lists the finals whose content is
    already in the ORIGINAL as safe to delete (a kept final with a stale origin copy included) and
    deletes them with the tree. Creates `<v>/<ot>/RELEASE` at the OT
    ORIGINAL tip with one `docs(changelog)` commit (one line per change, `(<hash>; <ot>)`), writes the
    hidden ref `refs/ot/<v>/<ot>` (`branches.ot_ref`, no tag) at the OT ORIGINAL tip, pushes RELEASE and the
    ref, deletes the OT subtree. Resumable.
  - **On `<v>/ORIGINAL`, on `develop`, or with `--version <v>`: the version release.** Refused,
    listing them, while an OT has no RELEASE or still has other branches. Otherwise `<v>/RELEASE` =
    `<v>/ORIGINAL` + every OT RELEASE squashed in as one commit, oldest first, then the version, `CHANGELOG.md` (the union of the OT sections) and README badge
    commits. An annotated tag is made locally. One push; the OT RELEASEs and `<v>/ORIGINAL` are
    deleted. A conflict stops with the steps: `git commit`, then `git release` resumes
    with the next OT.
  - `--reset --version <v>`: forgets the resume state of a version release that was given up.
    Refused while `<v>/RELEASE` exists.
- **Use it when:** the OT's branches are all integrated (OT release), or the OT RELEASEs are all
  done (version release).
- **Who:** human only. Review `CHANGELOG.md` on `<v>/RELEASE` before `git publicar` (edit and commit
  there).

### git release --reset

- **Syntax:** `git release --reset --version <v> [--yes]`
- **Does:** forgets the resume state of a version release given up: `qs.release.<v>.plan`,
  `.ots`, `.current` and `.tag` (git config only). Asks first; `--yes` skips the question.
  Refused, nothing changed, while `<version>/RELEASE` exists (it is the release in progress or
  prepared, and `git publicar` needs the tag name it keeps) or a rebase is stopped. The local tag
  itself is not deleted (`git tag -d <tag>` does that). Says "nothing to reset" when no state is
  left.
- **Use it when:** a cancelled release must not be resumed: delete `<version>/RELEASE` by hand
  first, then reset. Usually not needed: the next `git release` clears a stale state by itself.
- **Who:** human only.

### git publicar

- **Syntax:** `git publicar [tag] [--version <v>] [--yes] [--no-push]`
  and `git publicar --reset --version <v> [--yes]`; with `branches.delivery = pr`:
  `git publicar --version <v> --completar [tag]` and `git publicar --main [tag] [--completar]`
  (any other mix of those flags is refused with the usage)
- **Does:** `<version>/RELEASE` is rebased onto `develop` (if `develop` moved) and lands on it as
  **one commit** `chore(release): <tag>`, with `Commits:`, `Files:`, `Refs:` and `Squashed:` (and
  `Squashes:` for a combined version). The tag is annotated with its `CHANGELOG.md` entry and moved
  onto the new commit when needed. Release tags that `develop` does not reach (combined versions)
  are linked by one more commit, without file changes, on top of the release one; the plan lists
  them. One atomic push of `develop` and the tag; RELEASE is deleted.
  With two or more `RELEASE` branches `--version` is required: one release at a time. Conflicts on
  release-owned lines (version, README badge, CHANGELOG entries) are solved; any other conflict
  stops with the steps, and running it again after `git rebase --continue` resumes.
  `--reset --version <v>` forgets the publish state kept during the rebase; refused while a rebase
  is stopped.
- **Delivery:** `branches.delivery` decides how the release reaches `develop`: `push`, `pr` or
  `auto` (the default; `QS_BR_DELIVERY` overrides it). `auto` is `pr` when the remote has a forge
  provider and `gh` is logged in, otherwise `push`, and says so once. With `push` the command above
  is the whole step. With `pr`, step 1 does not touch `develop`: it makes the release commit on
  `<v>/RELEASE` (one single-parent commit with the tree of RELEASE), makes the tag locally
  (annotated, not pushed), pushes `<v>/RELEASE` with a lease, opens the pull request
  `<v>/RELEASE` -> `develop`, keeps its number and URL in `qs.publish.<v>.pr` and prints the next
  command: `git publicar --version <v> --completar`. A server that refuses the direct push (GH013,
  protected branch) prints the hint to use `pr`.
- **Use it when:** the release was reviewed.
- **Who:** human only.

### git publicar --version <v> --completar

- **Syntax:** `git publicar --version <v> --completar`
- **Does:** completes a version published with `delivery pr`, once its pull request is merged or
  its checks are green. It refuses, changing nothing, when the pull request is closed, its head is
  not the release tip, or its checks are pending or red. Then it lands the version: (a) a
  fast-forward push of the release tip and the tag to `develop`; (b) when the provider squashed the
  pull request, it verifies that the merge commit has the tree of `<v>/RELEASE`, then moves the tag
  onto that merge commit; (c) when the pull request is already merged, it only cleans up. Last, it
  links the loose tags. Any failure keeps `<v>/RELEASE`, the tag and the `qs.publish.<v>.*` state
  and names what to run again. It needs `origin`.
- **Use it when:** the pull request of `git publicar --version <v>` is merged in the provider
  (squash is fine), or its checks are green and it is about to be merged.
- **Who:** human only.

### git publicar --main [<tag>] [--completar]

- **Syntax:** `git publicar --main [<tag>] [--completar]`
- **Does:** moves `main` (`branches.main`, default `main`) to a release-tagged commit of `develop`.
  Without `<tag>` it takes the newest version tag on the line of `develop`. The tag must sit on the
  first-parent history of `develop`; otherwise nothing changes. With `push` it fast-forwards `main`
  to that commit with a lease. With `pr` it opens the pull request `develop` -> `main`, and only when
  the tip of `develop` is that tagged commit (or a link on top of it). When the commit that links
  loose tags sits on top of the release one, `main` moves to it too. `--completar` lands the
  fast-forward only and refuses anything else; use it after the pull request is merged or green.
- **Use it when:** a version is released in `develop` and `main` must follow it.
- **Who:** human only.

### git combinar

- **Syntax:** `git combinar [--incluir <v1,v2...>] [--contenida <v1,v2...>] [--version <v>] [--yes]`
- **Does:** asks yes/no for each `<v>/RELEASE` and the version of the result. A `RELEASE` without
  `develop` gets a temporary merge of `develop` (no branch moves; release-file conflicts are solved
  for `develop`, any other conflict stops with "nothing was changed"). The result starts at
  `develop` and gets one `chore(combine): <v> changes` squash per RELEASE with only its own
  changes, then the version, `CHANGELOG.md` (the **union** of the combined sections, each commit
  once) and README badge commits. A RELEASE that a later chosen one already holds (ancestor, its
  commits listed in the later history, or the same changes) is not squashed again; `--contenida`
  names, by hand, versions whose content a later one took in with its own conflict resolution. The joined branches are kept as `unmerged/<v>/RELEASE` (local and origin). The plan
  lists every rename before the confirmation (`--yes` answers it). All or nothing: commits are made
  in a temporary worktree, the local branches move in one transaction, then one `git push
  --atomic` to origin. Then `git publicar --version <v>` lands the result as one commit.
- **Use it when:** several prepared versions must reach `develop` as one.
- **Who:** human only.

## 8. Archived branches, quality and repository files

### git limpiar-unmerged

- **Syntax:** `git limpiar-unmerged [-n] [--yes]`
- **Does:** lists every branch under `unmerged/` and `unmerged-<date>/` (local, and on origin after
  `git fetch --prune`) as **integrated** (its changes are in `develop`: a simulated merge differs
  only in release files), **superseded by <ref>** (an ancestor of, or the same content as, an
  integrated archived branch or release tag), or **pending** (anything else). Deletes the integrated
  and superseded ones only: local with `git branch -D`, origin in one atomic push with leases. Each
  deletion prints `deleted <branch> (was <sha>)`, so `git branch <branch> <sha>` restores it.
  `-n` shows the states and the plan and changes nothing. A branch checked out in a worktree keeps
  its local copy (with a note).
- **Use it when:** after the releases, to tidy the archive. Run `-n` first; the local deletion is
  the lead's call, the deletion on origin the human's.
- **Who:** lead (local); human (origin).

### git encoding

- **Syntax:** `git encoding [--fix] [file...]`
- **Does:** checks that the changed files (staged, modified, new) are UTF-8 and free of text
  damaged by a wrong-encoding save; `--fix` repairs them (Windows-1252 bytes, double-encoded
  accents, accents turned into `?` or `�` taken back from the previous version). <!-- qs-allow-mojibake -->
- **Use it when:** a commit stops with `ENCODING`, or after editing with a tool you do not trust.
- **Who:** anyone. Check `git diff` after `--fix`.

### git repo-files

- **Syntax:** `git repo-files [-n] [--force NAME...]`
- **Does:** creates the missing standard files (README, CHANGELOG, VERSION, CONTRIBUTING ...
  DEVELOPMENT) from the git history and `pom.xml`; never overwrites; `--force NAME` regenerates one.
- **Use it when:** a repository without them; to refresh `CONTRIBUTORS.md` or `API.md`.
- **Who:** `-n` anyone; writing: lead.

### git configurar-github

- **Syntax:** `git configurar-github [--diff | --apply [--prune]] [--repo owner/repo] [--config file]`
- **Does:** applies the GitHub repository settings kept as code in the settings file (default: the
  suite's `.github/repo-settings.json`; `--config` picks another). `--diff` (the default) prints the
  differences with the live repository and changes nothing (GET calls only). `--apply` sends only
  the differing settings: the repository, the actions permissions and the rulesets matched by name
  (POST to create, PUT to update), so a second run sends nothing. `--prune`, with `--apply`, also
  deletes the rulesets that are not in the file. `--repo` defaults to the GitHub remote `origin`.
  Credentials come only from `gh auth login`; the command refuses when `GH_TOKEN` or `GITHUB_TOKEN`
  holds a value found in a tracked file. Exit: 0 done, 1 refused or failed, 2 usage.
- **Use it when:** once to set up a GitHub repository, and after changing its settings file.
- **Who:** human only. Agents are denied this command.

### git bug-conocido

- **Syntax:** `git bug-conocido [-n] "<where>" "<symptom>"`
- **Rule:** a bug found in a released version is documented **first** in `KNOWN_BUGS.md`, and that
  row reaches every open branch (develop, every `ORIGINAL`, every final) **before** the fix
  commits; the fix then updates or removes the row.
- **Does:** on the current branch (clean tree) commits one file: the new row in `KNOWN_BUGS.md`
  (`docs(bugs): <where>`, trailer `Known-bug: <date> <where>`); then copies that commit (as
  `cherry-pick -x`, with plumbing: no branch is checked out) to every other branch in scope and
  pushes each with a plain push. A branch checked out in another work tree, with diverged or
  unpushed commits, or with a conflict is skipped and reported (never forced). Prints one line per
  branch (ok / conflict / skipped) and the `git subir` each final still needs. `-n` only shows the
  plan. `main` and `RELEASE`, archived, TESTING and special branches are out of scope.
- **Use it when:** the first step of the fix of a bug found in a released version.
- **Who:** lead.

## 9. Plain git that is fine, and what never to do

- Fine: `git status`, `git diff`, `git log`, `git add`, `git commit`, `git switch`,
  `git stash`, `git push` of your own branch.
- Never: `git push --force` on an `ORIGINAL`, `develop` or `main` (`git subir` uses
  `--force-with-lease` on final branches and on `<v>/RELEASE` only); `git merge` into a final
  branch; `git rebase` of an `ORIGINAL` by hand (`git integra` does it, squash flow only); a branch
  named only `<version>`; a branch whose segment is `original` or `release` in any case, or `testing` under the squash flow;
  merging a TESTING branch; editing `VERSION`, the `pom.xml` version or the README badge by hand
  (the commands write them); `--no-verify` to get around the gate.

Details: [GIT-WORKFLOW.md](GIT-WORKFLOW.md) (model, versions, releases),
[QUALITY-RULES.md](QUALITY-RULES.md) (rules, encoding), [REPO-FILES.md](REPO-FILES.md).
