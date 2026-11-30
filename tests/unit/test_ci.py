"""Generic lint of every .github/workflows/*.yml (GJ7).

Per file: workflow-level permissions are exactly contents: read; no secrets. reference;
every uses: is pinned to a 40-char SHA with a "# vX" comment; every job has timeout-minutes;
concurrency never cancels runs (cancel-in-progress must not be true). Each rule also runs
against one bad temporary workflow so that a rule that stops failing is noticed.

python3 -m unittest tests.unit.test_ci -v
"""

import glob
import os
import re
import tempfile
import unittest

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOWS = os.path.join(ROOT, ".github", "workflows")

READ_ONLY = {"contents": "read"}
USES_LINE = re.compile(r"^\s*(?:-\s+)?uses:\s*(\S+)(.*)$")
PIN = re.compile(r"^[^@\s]+@[0-9a-f]{40}$")
VERSION_COMMENT = re.compile(r"^\s+#\s*v\d\S*\s*$")
SECRETS = re.compile(r"(?<![\w-])secrets\s*[.\[]")

BAD_PERMISSIONS = """name: bad
on: push
permissions:
  contents: write
jobs:
  job:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - run: echo hi
"""

BAD_SECRETS = """name: bad
on: push
permissions:
  contents: read
jobs:
  job:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: Use a secret
        env:
          TOKEN: ${{ secrets.DEPLOY_TOKEN }}
        run: echo "$TOKEN"
"""

BAD_PINS = """name: bad
on: push
permissions:
  contents: read
jobs:
  job:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@0b93645e9fea7318ecaed2b359559ac225c90a2b
"""

BAD_TIMEOUT = """name: bad
on: push
permissions:
  contents: read
jobs:
  job:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
"""

BAD_CONCURRENCY = """name: bad
on: push
permissions:
  contents: read
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
jobs:
  job:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - run: echo hi
"""


def _load(path):
    """Read a workflow file and parse its YAML.

    Args:
        path: absolute path of the workflow file.

    Returns:
        tuple: (text, doc) where doc is the parsed YAML (any type; None when empty).
    Raises:
        OSError: when the file cannot be read.
        yaml.YAMLError: when the file is not valid YAML.
    """
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    return text, yaml.safe_load(text)


def _rel(path):
    """Return a path relative to the repository root, for messages.

    Args:
        path: absolute path of a file.

    Returns:
        str: the path relative to ROOT, with forward slashes.
    """
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


def check_permissions(path):
    """Check that the workflow-level permissions are exactly contents: read.

    Args:
        path: absolute path of the workflow file.

    Returns:
        list: one message per finding; empty when the file is clean.
    Raises:
        OSError, yaml.YAMLError: when the file cannot be read or parsed.
    """
    _, doc = _load(path)
    if not isinstance(doc, dict):
        return ["not a YAML mapping"]
    if doc.get("permissions") != READ_ONLY:
        return [
            f"workflow permissions must be exactly contents: read, found {doc.get('permissions')!r}"
        ]
    return []


def check_secrets(path):
    """Check that the workflow never references the secrets context.

    Scans the raw text, so a reference inside any string is caught too.

    Args:
        path: absolute path of the workflow file.

    Returns:
        list: one "line N" message per secrets. reference; empty when there is none.
    Raises:
        OSError: when the file cannot be read.
    """
    with open(path, encoding="utf-8") as handle:
        lines = handle.read().splitlines()
    return [
        f"line {n}: secrets. reference is not allowed"
        for n, line in enumerate(lines, 1)
        if SECRETS.search(line)
    ]


def _yaml_uses(node, found):
    """Collect every value stored under a "uses" key, at any depth.

    Args:
        node: a parsed YAML node (dict, list or scalar).
        found: list that receives the string values, appended in place.
    Returns:
        list: the same list as found.
    """
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "uses" and isinstance(value, str):
                found.append(value)
            else:
                _yaml_uses(value, found)
    elif isinstance(node, list):
        for item in node:
            _yaml_uses(item, found)
    return found


def check_pins(path):
    """Check that every uses: is pinned to a 40-char SHA followed by a "# vX" comment.

    Local reusable workflows (uses: ./...) are exempt: they have no ref to pin. The raw
    lines are checked for the comment; the parsed YAML cross-checks that no uses: is hidden
    in a form the line scan cannot see (for example flow style).

    Args:
        path: absolute path of the workflow file.

    Returns:
        list: one message per unpinned or uncommented uses:; empty when clean.
    Raises:
        OSError, yaml.YAMLError: when the file cannot be read or parsed.
    """
    text, doc = _load(path)
    if not isinstance(doc, dict):
        return ["not a YAML mapping"]
    findings = []
    raw_values = []
    for number, line in enumerate(text.splitlines(), 1):
        match = USES_LINE.match(line)
        if not match or match.group(1).startswith("./"):
            continue
        value, rest = match.group(1), match.group(2)
        raw_values.append(value)
        if not PIN.match(value):
            findings.append(f"line {number}: uses {value} is not pinned to a 40-char SHA")
        elif not VERSION_COMMENT.match(rest):
            findings.append(f"line {number}: uses {value} has no '# vX' version comment")
    parsed = sorted(v for v in _yaml_uses(doc, []) if not v.startswith("./"))
    if sorted(raw_values) != parsed:
        findings.append("uses: found in the YAML but not as a plain line (flow style?)")
    return findings


def check_timeouts(path):
    """Check that every job declares timeout-minutes.

    A job that calls a reusable workflow (uses:) is exempt: GitHub refuses timeout-minutes
    there, and the called workflow's own jobs carry theirs.

    Args:
        path: absolute path of the workflow file.

    Returns:
        list: one message per job without timeout-minutes; empty when clean.
    Raises:
        OSError, yaml.YAMLError: when the file cannot be read or parsed.
    """
    _, doc = _load(path)
    if not isinstance(doc, dict):
        return ["not a YAML mapping"]
    jobs = doc.get("jobs") or {}
    if not isinstance(jobs, dict):
        return ["jobs is not a mapping"]
    return [
        f"job {name} has no timeout-minutes"
        for name, job in jobs.items()
        if not isinstance(job, dict) or ("timeout-minutes" not in job and "uses" not in job)
    ]


def _cancels(concurrency):
    """Tell whether a concurrency block may cancel a running run.

    Args:
        concurrency: the parsed concurrency value (dict, string or None).
    Returns:
        bool: True when cancel-in-progress is true or an unproven expression.
    """
    if not isinstance(concurrency, dict):
        return False
    value = concurrency.get("cancel-in-progress")
    if value is None or value is False:
        return False
    return not (isinstance(value, str) and value.strip().lower() == "false")


def check_concurrency(path):
    """Check that no concurrency block (workflow or job) can cancel runs.

    Cancelling would drop runs on main, develop and tags, so cancel-in-progress must be
    absent or false. An expression is refused too: it cannot be proven to spare those refs.

    Args:
        path: absolute path of the workflow file.

    Returns:
        list: one message per concurrency block that may cancel; empty when clean.
    Raises:
        OSError, yaml.YAMLError: when the file cannot be read or parsed.
    """
    _, doc = _load(path)
    if not isinstance(doc, dict):
        return ["not a YAML mapping"]
    findings = []
    if _cancels(doc.get("concurrency")):
        findings.append("workflow concurrency may cancel runs on main/develop/tags")
    jobs = doc.get("jobs") if isinstance(doc.get("jobs"), dict) else {}
    for name, job in jobs.items():
        if isinstance(job, dict) and _cancels(job.get("concurrency")):
            findings.append(f"job {name} concurrency may cancel runs on main/develop/tags")
    return findings


class WorkflowLintTest(unittest.TestCase):
    """One test per rule: every current workflow passes, one bad workflow fails."""

    def _workflows(self):
        """Return the sorted workflow paths and check that there are some.

        Returns:
            list: absolute paths of .github/workflows/*.yml.
        """
        paths = sorted(glob.glob(os.path.join(WORKFLOWS, "*.yml")))
        self.assertTrue(paths, "no workflow files found")
        return paths

    def _assert_clean(self, check):
        """Assert that a rule reports nothing on every current workflow.

        Args:
            check: the check function of the rule.
        """
        findings = []
        for path in self._workflows():
            findings.extend(f"{_rel(path)}: {msg}" for msg in check(path))
        self.assertEqual(findings, [])

    def _assert_flags(self, check, text):
        """Assert that a rule reports a bad temporary workflow.

        Args:
            check: the check function of the rule.
            text: the content of the bad workflow.
        """
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "bad.yml")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)
            self.assertTrue(check(path), "the bad workflow must be flagged")

    def test_permissions_contents_read_only(self):
        """Workflow-level permissions are exactly contents: read."""
        self._assert_clean(check_permissions)
        self._assert_flags(check_permissions, BAD_PERMISSIONS)

    def test_no_secrets_reference(self):
        """No workflow references the secrets context (GJ7: none allowed)."""
        self._assert_clean(check_secrets)
        self._assert_flags(check_secrets, BAD_SECRETS)

    def test_uses_pinned_to_sha_with_version(self):
        """Every uses: is pinned to a 40-char SHA followed by a "# vX" comment."""
        self._assert_clean(check_pins)
        self._assert_flags(check_pins, BAD_PINS)

    def test_every_job_has_timeout(self):
        """Every job declares timeout-minutes."""
        self._assert_clean(check_timeouts)
        self._assert_flags(check_timeouts, BAD_TIMEOUT)

    def test_concurrency_never_cancels(self):
        """No concurrency block can cancel runs on main, develop or tags."""
        self._assert_clean(check_concurrency)
        self._assert_flags(check_concurrency, BAD_CONCURRENCY)


if __name__ == "__main__":
    unittest.main()
