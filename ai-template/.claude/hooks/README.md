Hooks for Claude Code are declared in ../settings.json. All of them run from the suite folder: a
project holds no copy of them.

- Quality gate (after an edit): `<SUITE>/scripts/qs-run.sh --hook` reads the edited file from the
  hook JSON on stdin.
- Guard (before a tool call): `qs-guard.sh` refuses, for the agent only, an edit that weakens
  `.quality-rules.json`, the hooks or the agent settings (also any change of the `plugin` or
  `plugins` entries of `opencode.json`), and the commands that destroy work:
  `git reset --hard`, `git checkout -- .` or `git restore .` over uncommitted changes,
  `git clean -f`, forced pushes, `--no-verify`, changes of `core.hooksPath`, and recursive
  removal of `.git`, of the whole project or outside it (temporary folders are allowed). You can
  always do the same by hand. It is a safety net, not a sandbox: a program that the agent writes
  and runs is not inspected. When the guard itself fails, it warns and lets the call pass.
