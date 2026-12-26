# AGENTS.md - project rules for AI agents

> AGENTS.md standard: Cline, Kilo Code, Copilot and others read it. Shared memory: every agent
> reads this first.

## Project

- What it is, for whom, current goal (1-2 sentences).
- Stack: Java <version>, Maven, <frameworks>.

## Hard rules

- Every change passes the quality suite (format + Checkstyle + PMD + XML/MD/Docker).
- Never commit with `--no-verify`.
- Contract tests: written by a person or by a mode that does not implement.
- Never invent APIs. In doubt, find the signature in the code.

## Conventions

- Names, packages, errors, logging: <summary>.
- XML and Markdown are formatted automatically. Do not fight the formatter.

## Work in blocks

- Split each task into small checkable parts, one responsibility each.
- Block done: run the suite, write a summary, pass it on.
- Cheap model for mechanical work. Strong model for design and algorithms.

## Source of truth

- Spec and decisions: `docs/spec/` and `docs/adr/`.
- This file wins over any assumption of the agent.
