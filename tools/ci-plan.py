#!/usr/bin/env python3
"""ci-plan - FJ1: computes the check range of a GitHub event for the `plan` job of ci.yml.

  python3 tools/ci-plan.py [--event-name N] [--event-path P] [--repository R] [--sha S]
                           [--ref REF]

Defaults come from GITHUB_EVENT_NAME, GITHUB_EVENT_PATH, GITHUB_REPOSITORY, GITHUB_SHA and
GITHUB_REF. Prints one `key=value` line per output (ref, before, after, pr_base, fork, forced,
nothing_new, flow_run, quality_run), ready to append to $GITHUB_OUTPUT. An empty `before`
means a new ref (no previous commit). Pull-request `before` is the base sha; the workflow
refines it to the merge base once the repository is checked out.

Exit codes: 0 plan printed, 2 unreadable event or unknown event shape.
"""

import argparse
import json
import os
import sys

ZERO = "0" * 40
KEYS = [
    "ref",
    "before",
    "after",
    "pr_base",
    "fork",
    "forced",
    "nothing_new",
    "flow_run",
    "quality_run",
]


def _bool(value):
    """Render a boolean the way GitHub outputs compare it.

    Args:
        value: any truthy or falsy value.
    Returns:
        str: "true" or "false".
    """
    return "true" if value else "false"


def _clean(sha):
    """Turn the all-zero sha of GitHub into the empty string.

    Args:
        sha: a commit sha, the zero sha, or None.
    Returns:
        str: the sha, or "" when it is missing or the zero sha.
    """
    return "" if not sha or sha == ZERO else sha


def _is_external(event, repository):
    """Tell whether a pull request comes from a fork or a bot.

    Args:
        event: the parsed pull_request event payload.
        repository: owner/name of the repository that runs the workflow.
    Returns:
        bool: True for a fork head, a dependabot branch or a "[bot]" sender.
    """
    pr = event.get("pull_request") or {}
    head = pr.get("head") or {}
    head_repo = (head.get("repo") or {}).get("full_name") or ""
    login = (event.get("sender") or {}).get("login") or ""
    return (
        head_repo != repository
        or (head.get("ref") or "").startswith("dependabot/")
        or login.endswith("[bot]")
    )


def _finish(plan):
    """Fill the run flags of a plan from its range.

    Args:
        plan: dict with ref, before, after, pr_base, fork, forced and an optional kind.
    Returns:
        dict: the same dict with nothing_new, flow_run and quality_run set. A push with no new
        commit ends in `plan`; a delete runs flow only (tag and branch deletion are judged
        there); everything else runs every job.
    """
    kind = plan.pop("kind", "range")
    nothing = kind == "range" and bool(plan["before"]) and plan["before"] == plan["after"]
    plan["nothing_new"] = _bool(nothing)
    plan["flow_run"] = _bool(not nothing)
    plan["quality_run"] = _bool(not nothing and kind != "delete")
    return plan


def plan_for(event_name, event, repository, sha, ref):
    """Compute the plan of one event.

    Args:
        event_name: GITHUB_EVENT_NAME (push, pull_request, delete, schedule, ...).
        event: the parsed event payload (may be empty for schedule and workflow_dispatch).
        repository: owner/name of the repository.
        sha: GITHUB_SHA, used when the payload has no commit (delete, schedule, dispatch).
        ref: GITHUB_REF, used when the payload has no ref.
    Returns:
        dict: the values of KEYS as strings.
    Raises:
        ValueError: when a push or pull_request payload lacks its commits.
    """
    base = {"before": "", "pr_base": "", "fork": "false", "forced": "false"}
    if event_name == "push":
        after = event.get("after")
        if not after or not event.get("ref"):
            raise ValueError("push event without ref or after")
        base.update(ref=event["ref"], forced=_bool(event.get("forced")))
        if event.get("deleted"):
            return _finish({**base, "after": _clean(sha), "kind": "delete"})
        return _finish({**base, "before": _clean(event.get("before")), "after": after})
    if event_name in ("pull_request", "pull_request_target"):
        pr = event.get("pull_request") or {}
        head, target = pr.get("head") or {}, pr.get("base") or {}
        if not head.get("sha") or not target.get("sha"):
            raise ValueError("pull_request event without head or base sha")
        base.update(
            ref="refs/heads/" + str(head.get("ref") or ""),
            before=target["sha"],
            after=head["sha"],
            pr_base=target.get("ref") or "",
            fork=_bool(_is_external(event, repository)),
        )
        return _finish({**base, "kind": "pr"})
    if event_name == "delete":
        kind = "tags" if event.get("ref_type") == "tag" else "heads"
        base.update(ref=f"refs/{kind}/{event.get('ref') or ''}", after=_clean(sha))
        return _finish({**base, "kind": "delete"})
    base.update(ref=ref or "", after=_clean(sha))
    return _finish({**base, "kind": "full"})


def main(argv=None):
    """Read the event, print the plan as key=value lines.

    Args:
        argv: argument list (default: sys.argv[1:]).
    Returns:
        int: 0 on success, 2 when the event file is unreadable or malformed.
    """
    env = os.environ
    parser = argparse.ArgumentParser(description="plan the ranges of a GitHub event")
    parser.add_argument("--event-name", default=env.get("GITHUB_EVENT_NAME", ""))
    parser.add_argument("--event-path", default=env.get("GITHUB_EVENT_PATH", ""))
    parser.add_argument("--repository", default=env.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--sha", default=env.get("GITHUB_SHA", ""))
    parser.add_argument("--ref", default=env.get("GITHUB_REF", ""))
    args = parser.parse_args(argv)
    event = {}
    try:
        if args.event_path:
            with open(args.event_path, encoding="utf-8") as handle:
                event = json.load(handle)
        plan = plan_for(args.event_name, event, args.repository, args.sha, args.ref)
    except (OSError, ValueError) as exc:
        print(f"ci-plan: {exc}", file=sys.stderr)
        return 2
    for key in KEYS:
        print(f"{key}={plan[key]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
