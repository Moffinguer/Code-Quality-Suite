---
date: 2026-11-30
applies_to: [shell, flow-checks, ci]
source: 8.0.0 waves 2-3 integration (weekly checks)
---

Context: flow checks that emit a weekly reminder, controlled by an environment switch
(QS_FC_WEEKLY=1) so that CI and local runs can ask for the weekly signal.
What happened: a check decided its result from the current date, so the same branch passed on
one day and failed on another.
Why: the date was read inside the check's verdict instead of only inside the reminder output.
Do instead: give every check the same weekly signal (the QS_FC_WEEKLY switch and the shared
`fc_weekly` helper) and keep the pass or fail verdict independent of the date. Date-based output
is a notice, never a gate.
Enforce: proposed test: run each check with a fixed and a shifted clock and compare verdicts.
