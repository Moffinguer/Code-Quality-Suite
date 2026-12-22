---
name: concise-output
description: Always use, in every answer and report from any agent. Sets the output style: short answers, no step narration, data first, and a quick-read summary with pros and cons whenever a change raises doubts or a task ends.
---

# Concise output

Applies to every answer, agent report and commit or PR message.

## Style

- Answer short: the data first, then only what the reader needs to act.
- Do not repeat what the human already knows or what was already said in the conversation.
- Do not narrate steps ("first I read, then I edit..."). Report the result.
- Touch only what is essential; if something is outside the brief, mention it in one line.
- No filler, no emojis, no courtesy phrases, no summaries of what was just said.
- Absolute paths and exact commands when they help verification.

## Quick-read summary (mandatory)

Use it every time a change raises doubts and at the end of a task. Fixed format, nothing dense:

1. One line: what was done or what is proposed.
2. Pros: 2 to 4 bullets.
3. Cons: 2 to 4 bullets.
4. One line: what is missing or what needs a decision ("nothing" if nothing is missing).

Example:

```text
Proposal: save the state in RESUME before each step of the plan.
- Pros:
  - If the session is cut, it resumes without re-reading the history.
  - Each step is recorded and easy to review.
- Cons:
  - One more step per task, with some token cost.
  - RESUME can go stale if nobody updates it.
Missing: decide whether RESUME goes in pending-work or in a new file.
```

## Rules

- The summary goes at the end of the report; it does not replace the main data.
- If there is no doubt and no change to summarise, do not add an empty section.
- If there is a pending decision for the human, the summary writes it on the last line.
- Documents and information are in Spanish; code, identifiers and comments are in English.
