#!/usr/bin/env bash
# Case: the image follows the content of a suite git checkout, not only its VERSION; a pinned
# copy (no .git) is never rebuilt. Uses the fake docker, with its own image tag.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

export FAKE_DOCKER_DIR="$T/docker-fp"
CALLS="$FAKE_DOCKER_DIR/calls.log"
CK="$T/fp-suite"
mkdir -p "$CK/registry" "$CK/install"
cp -r "$SUITE/VERSION" "$SUITE/Dockerfile" "$SUITE/.dockerignore" "$SUITE/engine" "$SUITE/schema" \
	"$SUITE/config" "$SUITE/scripts" "$CK/"
cp "$SUITE/registry/registry.json" "$CK/registry/"
cp "$SUITE/install/qs-install" "$CK/install/"
git init -q "$CK"

# ensure [CODE]: forget the logged calls, then run qs_ensure_image of the copy (or CODE).
ensure() {
	rm -f "$CALLS"
	QUALITY_SUITE_DIR="$CK" QUALITY_SUITE_IMAGE=qs-dev-fp:t bash -c \
		'set -euo pipefail; . "$QUALITY_SUITE_DIR/scripts/qs-docker-lib.sh"; eval "$1"' _ "${1:-qs_ensure_image}" \
		>"$T/fp.out" 2>&1 || fail "ensure: $(cat "$T/fp.out")"
}
# built: whether the last `ensure` built anything. Returns: 0 yes, 1 no.
built() { grep -q '^build ' "$CALLS"; }

ensure
built && ok "first run builds" || fail "no first build"
ensure
! built && ok "same fingerprint: no build" || fail "rebuilt without changes"
mkdir -p "$CK/engine/__pycache__"
: >"$CK/engine/__pycache__/x.pyc"
ensure
! built && ok "ignored files: no build" || fail "rebuilt for __pycache__"

printf '# edit\n' >>"$CK/engine/qs.py"
ensure
built && ! grep -q '^LAYER' "$CALLS" && ok "changed engine: base rebuilt" || fail "changed engine: $(cat "$CALLS")"

ensure 'qs_install_langs python'
printf '# edit 2\n' >>"$CK/engine/qs.py"
ensure
grep -q '^LAYER qs-dev-fp:t -> qs-dev-fp:tmp-[0-9-]* : engine' "$CALLS" && ok "tools: engine copied over them" ||
	fail "tools: $(cat "$CALLS")"
ensure 'qs_ensure_image; qs_label qs-dev-fp:t qs.langs'
! built && grep -qx python "$T/fp.out" && ok "tools: still listed, no second build" || fail "tools lost"

rm -rf "$CK/.git" "$FAKE_DOCKER_DIR"
ensure
printf '# edit 3\n' >>"$CK/engine/qs.py"
ensure
! built && ok "pinned copy, image without label: no build" || fail "pinned copy rebuilt"
