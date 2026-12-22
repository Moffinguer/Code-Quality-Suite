---
name: live-output
description: Use always when a script or long command is launched. The human must see its output in real time, not only that it was launched.
---

# Live output

Saying "X was launched" is not enough. The human wants to see what the command writes while it runs.

## Rules

1. Long things (quality gate, tests, build, install, data script) are launched with their output
   written to a log file, for example `<temp>/<name>.log`.
2. Open a visible terminal tab of the client that follows that file:
   - PowerShell: `Get-Content -Wait -Tail 40 <file>`
   - bash: `tail -f <file>`
3. Alternative: run the command directly in that tab, so the output appears there without an
   intermediate file.
4. Reuse the tab if it already exists for that task; do not open a new one for each command.
5. Close or stop the tab when the command ends (Ctrl+C on the follow, or close the tab). State in
   the report whether it was left open.
6. Never poll the file for the human: do not check the log in a loop or repeat `sleep` to see if
   it has advanced. The tab already shows the output.
7. Combine with `never-idle`: while it runs, carry on with work that does not depend on the
   result. Review the result when the command ends.

## Checklist

- [ ] The command's output is written to a file or runs in a visible tab.
- [ ] A tab shows it, reused if it already existed.
- [ ] When it ends, the tab is closed or stopped, and this is reported.
- [ ] No polling was done for the human.
