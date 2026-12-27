"""Tools of the slow checks (engine/slow_checks.py).

No language lists them, so no commit ever runs or installs them: scripts/slow-checks.sh
installs each one (`tool:<id>`) the first time a project enables its check.
"""

from core import A_GO, gh, script, tool

tool(
    "diff-cover",
    "deep",
    "diff-cover",
    {"check": ["diff-cover"]},
    bin="diff-cover",
    install=[
        script(
            "python3 -m venv /opt/qs/venv/diff-cover"
            " && /opt/qs/venv/diff-cover/bin/pip install --no-cache-dir"
            " --disable-pip-version-check -q --require-hashes --only-binary=:all:"
            " -r {suite}/config/slow-checks-requirements.txt"
            " && ln -sf /opt/qs/venv/diff-cover/bin/diff-cover /opt/qs/bin/diff-cover"
        )
    ],
    default_enabled=False,
    homepage="https://github.com/Bachmann1234/diff_cover",
    license="Apache-2.0",
)

tool(
    "osv-scanner",
    "deep",
    "OSV-Scanner",
    {"check": ["osv-scanner"]},
    bin="osv-scanner",
    install=[
        gh(
            "google/osv-scanner",
            "v2.8.1",
            "osv-scanner_linux_{arch}",
            ["osv-scanner=osv-scanner_linux_{arch}"],
            arch=A_GO,
            sha256={
                "amd64": "57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f",
                "arm64": "883a9bd165b837e92a745ec87d7a307d663420009f553d1a78415a399a7d63fc",
            },
        )
    ],
    default_enabled=False,
    homepage="https://google.github.io/osv-scanner/",
    license="Apache-2.0",
)

# why: the publisher gives no checksum for this archive; the value was computed from two
# separate downloads
tool(
    "spotbugs",
    "deep",
    "SpotBugs",
    {"check": ["spotbugs"]},
    bin="spotbugs",
    install=[
        gh(
            "spotbugs/spotbugs",
            "4.10.5",
            "spotbugs-{tag}.tgz",
            ["spotbugs=bin/spotbugs"],
            arch=None,
            sha256="cce3244900cc215ccd9f5a8db29ed9468fc47824faf662f4fad005343d96007e",
        )
    ],
    needs=["java"],
    default_enabled=False,
    homepage="https://spotbugs.github.io/",
    license="LGPL-2.1-or-later",
)
