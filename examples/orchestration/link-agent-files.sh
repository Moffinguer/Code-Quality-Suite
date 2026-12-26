#!/usr/bin/env bash
# =============================================================================
# link-agent-files.sh — write the per-tool files from one AGENTS.md, so that
# there are not 5 copies to maintain. Source of truth: AGENTS.md.
#   Usage: ./link-agent-files.sh [path-to-repo]
# =============================================================================
set -euo pipefail
ROOT="${1:-$(pwd)}"
cd "$ROOT"
[ -f AGENTS.md ] || {
	echo "No AGENTS.md in $ROOT" >&2
	exit 1
}

# Claude Code: an import (no duplicated content).
if [ ! -e CLAUDE.md ]; then printf '@AGENTS.md\n' > CLAUDE.md; echo "  CLAUDE.md -> @AGENTS.md"; fi

# Gemini CLI: symlink on Linux/Mac, copy on Windows.
if [ ! -e GEMINI.md ]; then
	if ln -s AGENTS.md GEMINI.md 2>/dev/null; then
		echo "  GEMINI.md -> symlink"
	else
		cp AGENTS.md GEMINI.md
		echo "  GEMINI.md -> copy"
	fi
fi

echo "Done. Edit only AGENTS.md; Cursor/Copilot/Codex/Cline read it natively."
