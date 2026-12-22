---
name: lean-resources
description: Use always, in every session and every agent: disconnect the connectors, MCP servers and external tools that are not needed, keep a live context summary in project memory, and spend the minimum on external resources (network, docker images, expensive models).
---

# Lean resources

Applies to every session and every agent, from the first command.

## Connectors and external tools

- At the start, list only the connectors and MCP servers the task needs. Disconnect the rest.
- A connector is reconnected only when a specific step needs it, and disconnected again when that step ends.
- Do not load deferred tool schemas that will not be used.

## Live context summary

- Keep in project memory a short summary: what is being done, decisions taken, next step. Update it after each relevant step.
- This way the session can be resumed without depending on the chat history.
- Do not copy long outputs into the summary: only paths, ids and conclusions.

## Minimum use of external resources

- Network calls: only the essential ones. A simple public read is done with a direct request, not with a browser.
- Docker images: do not rebuild if the existing one works. Rebuild only if the Dockerfile or its dependencies change.
- Models: use the cheapest one that works for the task. Reserve the expensive models for planning and review.
- Respect the data class: `regulated` data never goes to external endpoints that are not allowed.

## Reading and output

- Read only what each file needs: line ranges, headers, `grep` before reading in full.
- Filter command output: `head`, `tail`, `grep` or counts. Never dump whole logs.
- If an output is cut, ask for the missing fragment, not the whole file.

## Checklist

- [ ] Only the connectors and MCP servers of this step are connected.
- [ ] The live summary in memory is up to date (done, decisions, next step).
- [ ] No unnecessary network call or docker image.
- [ ] The cheapest model that works is used.
- [ ] Files read by ranges and outputs filtered.
