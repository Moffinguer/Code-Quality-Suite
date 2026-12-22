#!/usr/bin/env bash
# require-bash.sh - refuse to install with a bash that is too old. Sourced by the installers
# before they touch anything; defines one function and changes no shell option.
# It must stay readable by bash 3.2 (the /bin/bash of macOS), which is the shell it rejects.
#   QS_TEST_OS / QS_TEST_BASH_MAJOR  replace `uname -s` and the bash major version (tests only)

# qs_require_bash: on macOS require bash 5 or newer (Homebrew); other systems always pass.
# Arguments: none. Return value: 0 when the shell is good enough; 1 otherwise, after printing
# the reason and the brew command to stderr.
qs_require_bash() {
	local os major
	os="${QS_TEST_OS:-$(uname -s)}"
	major="${QS_TEST_BASH_MAJOR:-${BASH_VERSINFO[0]}}"
	[ "$os" = Darwin ] || return 0
	[ "$major" -lt 5 ] || return 0
	echo "[quality-suite] ERROR: bash 5 or newer is required on macOS (this shell is bash $major)." >&2
	echo "                Install it with:  brew install bash" >&2
	echo "                then open a new terminal ('bash --version' must show 5) and run this again." >&2
	echo "                Nothing was installed." >&2
	return 1
}
