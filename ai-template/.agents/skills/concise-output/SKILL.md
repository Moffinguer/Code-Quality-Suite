---
name: concise-output
description: Always use, in every answer and report from any agent. Sets the output style: short answers, no step narration, data first, and pros and cons only when the human has to decide.
---

# Concise output

Applies to every answer, agent report and commit or PR message.

## Style

- Answer first, in the first sentence; then only what the reader needs to act.
- One idea per sentence, short words. No greetings, hedges or closing recap.
- Never drop a "not", a number or a condition to save words.
- Write full, plain sentences for security warnings, actions that cannot be undone, ordered steps
  and questions to the human.
- Do not repeat what the human already knows or what was already said in the conversation.
- Do not narrate steps ("first I read, then I edit..."). Report the result.
- Touch only what is essential; if something is outside the brief, mention it in one line.
- No filler, no emojis.
- Absolute paths and exact commands when they help verification.

## Pros and cons

Only when the human has a decision to make or a doubt to settle. Fixed format, nothing dense:

1. One line: what is proposed.
2. Pros: 2 to 4 bullets.
3. Cons: 2 to 4 bullets.
4. One line: the decision that is needed.

Example:

```text
Proposal: save the state in RESUME before each step of the plan.
- Pros:
  - If the session is cut, it resumes without re-reading the history.
  - Each step is recorded and easy to review.
- Cons:
  - One more step per task, with some token cost.
  - RESUME can go stale if nobody updates it.
Decision: whether RESUME goes in pending-work or in a new file.
```

## Rules

- They go at the end of the report and do not replace the main data.
- If there is nothing to decide, leave it out: report the result and stop.
- Write to the human in the language they use; code, identifiers and comments are in English.
