# TokenEconomizer trial

An optional trial of [TokenEconomizer](https://github.com/microsoft/TokenEconomizer), a Microsoft plugin that learns from past
sessions of one repository. Nothing here is installed by the suite: a person runs these steps, in one repository that they chose.

The facts below were read on 2026-12-27 in the files of the pinned commit. Nothing was installed or run.

| Item | Value |
| --- | --- |
| Version | `v0.1.0` |
| Commit | `ec8ff5ec7ed5924520ee71b705a920ee64fe2918` |
| Licence at that commit | Apache-2.0 (`LICENSE` file). The `main` branch says MIT today |
| Needs | Claude Code (see the limits), Python 3.10 or newer |

## Limits, read them first

- **Claude Code version.** `v0.1.0` supports **2.1.300 to 2.1.310**. The `main` branch of the project says 2.1.300 to 2.1.329, but
  that is newer code than this trial pins. Its authors did not test newer versions. Run `claude --version`: outside the range,
  do not start the trial.
- **Its judge sends part of the session to the same Claude account.** When a turn looks stuck, the plugin runs `claude -p` with a
  summary of that turn. Do **not** use it with regulated data unless that account allows it. To stop those calls, also set
  `loopguard=off`.
- **The plugin can change `.claude/settings.local.json`** of the repository: it adds `permissions.deny` rows for the tools that
  you accept. `git ia --actualizar` keeps that file.
- **Windows is not confirmed.** Its hooks are `sh` scripts and its file lock does nothing on Windows. Try it, and stop if
  `/tokeneconomizer:status` shows an error.
- What it learns stays in `~/.tokeneconomizer`.

## Install

1. Clone it in a folder that stays: the plugin runs from the clone.

   ```sh
   git clone https://github.com/microsoft/TokenEconomizer.git
   git -C TokenEconomizer checkout --detach ec8ff5ec7ed5924520ee71b705a920ee64fe2918
   ```

2. Check the commit. It must print the commit of the table.

   ```sh
   git -C TokenEconomizer rev-parse HEAD
   ```

3. Do not run `git pull` in the clone during the trial: it would change the version.
4. Write down the date and time: it splits "before" from "after".
5. Go to the trial repository and add the plugin for that repository only. The default scope is every repository.

   ```sh
   claude plugin marketplace add /full/path/to/TokenEconomizer
   claude plugin install tokeneconomizer@tokeneconomizer --scope local
   ```

## Settings for the trial

Set them in the trial repository **before the first session**. By default the plugin removes tools without asking.

```sh
/full/path/to/TokenEconomizer/plugin/scripts/te --host claude config set toolprune=propose
/full/path/to/TokenEconomizer/plugin/scripts/te --host claude config set microskills=off
/full/path/to/TokenEconomizer/plugin/scripts/te --host claude config
```

| Setting | Value | Why |
| --- | --- | --- |
| `toolprune` | `propose` | it only proposes; a person accepts each tool |
| `microskills` | `off` (the default) | it adds model calls |
| `feedback` | `off` in versions that have it | `v0.1.0` has no such setting and asks nothing. If you move to a newer commit, run `config set feedback=off --global` |

Then start `claude` and run these, once:

```text
/tokeneconomizer:status
/tokeneconomizer:toolprune refresh-catalog
```

When it proposes tools, read the list and accept them **one by one**. `apply` with no name accepts all of them.

```text
/tokeneconomizer:toolprune
/tokeneconomizer:toolprune apply ToolName
```

## Measure

`session_tokens.py` reads the session records of one repository and prints only numbers: never text, names or paths of the sessions.
It needs 10 sessions or more before the install and 10 or more after it.

```sh
python3 experiments/tokeneconomizer/session_tokens.py \
    ~/.claude/projects/THE-FOLDER-OF-THE-TRIAL-REPOSITORY \
    --installed-at 2026-01-31T18:00:00+01:00
```

The folder name is the path of the repository with every character that is not a letter or a number turned into `-`.

- **The record format is not a public contract.** The
  [documentation](https://code.claude.com/docs/en/sessions#where-transcripts-are-stored) gives the folder and says that the format is
  internal and changes between versions. The fields that the program reads (`type`, `timestamp`, `message.id`, `message.usage`) are
  the ones that the reader of the plugin uses at the pinned commit. The program was tested only with made-up records. When it does
  not recognise a record, it says so.
- **The calls of the plugin are not in the records.** It runs them without saving a session. Add the cost that
  `/tokeneconomizer:status` reports.
- **Claude Code deletes old records** (30 days by default). Copy the folder, or raise `cleanupPeriodDays`, before you start.
- A session that began before the install and went on after it is left out.
- The figures are tokens, not money: a cached token costs much less than a new one. Compare each column, not only the total.
- The tasks before and after are not the same, so a small difference proves nothing.

Exit codes: 0 compared, 2 not compared (the reason is printed).

## Remove

1. In the trial repository, give the tools back: `/tokeneconomizer:toolprune restore`.
2. Remove the plugin:

   ```sh
   claude plugin uninstall tokeneconomizer@tokeneconomizer --scope local
   claude plugin marketplace remove tokeneconomizer
   ```

3. Delete what it learned and the clone:

   ```sh
   rm -rf ~/.tokeneconomizer
   rm -rf /full/path/to/TokenEconomizer
   ```

4. Optional: remove the `/.claude/settings.local.json` line that it may have added to `.git/info/exclude`.
