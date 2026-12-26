#!/usr/bin/env bash
# Case: a new suite version starts from the image of another version when both install the same
# tools (same layers of the Dockerfile stage "toolbase"). Uses the fake docker behind a shim that
# also answers the layer list of an image, read from $FAKE_DOCKER_DIR/layers.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / QS_HOME.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"

export FAKE_DOCKER_DIR="$T/il-docker" QS_HOME="$T/il-home"
CALLS="$FAKE_DOCKER_DIR/calls.log"
V="$(tr -d '[:space:]' <"$SUITE/VERSION")"
REPO=qs-dev-il

# why a copy without .git: a pinned copy has no fingerprint, the harder path for a reused image
CK="$T/il-suite"
mkdir -p "$CK"
cp -r "$SUITE/VERSION" "$SUITE/Dockerfile" "$SUITE/engine" "$SUITE/scripts" "$CK/"

REAL="$(command -v docker)"
mkdir -p "$T/il-bin"
cat >"$T/il-bin/docker" <<SHIM
#!/usr/bin/env bash
if [ "\$1 \$2 \$4" = "image inspect {{json .RootFS.Layers}}" ]; then
	cat "\$FAKE_DOCKER_DIR/layers/\${5##*:}"
	exit
fi
exec "$REAL" "\$@"
SHIM
chmod +x "$T/il-bin/docker"
export PATH="$T/il-bin:$PATH"

# image TAG LAYERS: store a fake image with tools and that layer list.
image() {
	printf '{"labels": {"org.opencontainers.image.title": "code-quality-suite", "qs.langs": "python", "qs.layers": "1"}}' \
		>"$FAKE_DOCKER_DIR/$REPO@$1.json"
	printf '%s\n' "$2" >"$FAKE_DOCKER_DIR/layers/$1"
}

# fresh: empty docker store whose "toolbase" stage has the layers a and b.
fresh() {
	rm -rf "$FAKE_DOCKER_DIR"
	mkdir -p "$FAKE_DOCKER_DIR/layers"
	printf '["a","b"]\n' >"$FAKE_DOCKER_DIR/layers/toolbase"
}

# build: run build-image.sh for the current version, its output in $T/il.out.
build() {
	bash "$CK/scripts/build-image.sh" "$CK" "$REPO:$V" >"$T/il.out" 2>&1 || fail "build: $(cat "$T/il.out")"
}

fresh
image 1.0.0 '["a","b","c"]'
image 1.2.0 '["a","b","d"]'
image 1.3.0 '["a","x","e"]'
build
grep -qx "tag $REPO:1.2.0 $REPO:$V" "$CALLS" &&
	ok "IL1 the highest version with the same tool layers is reused" || fail "IL1: $(cat "$CALLS")"
grep -q "^LAYER $REPO:$V -> $REPO:$V : engine" "$CALLS" && ! grep -q 'qs-install' "$CALLS" &&
	ok "IL2 only the engine is copied over it, even for a pinned copy" || fail "IL2: $(cat "$CALLS")"
grep -q '"qs.langs": "python"' "$FAKE_DOCKER_DIR/$REPO@$V.json" &&
	ok "IL3 the installed languages stay listed" || fail "IL3"

fresh
image 1.0.0 '["a","x"]'
build
! grep -q '^tag .*:1.0.0 ' "$CALLS" && grep -q '"qs.langs": ""' "$FAKE_DOCKER_DIR/$REPO@$V.json" &&
	ok "IL4 other tool layers: the image is built as new" || fail "IL4: $(cat "$CALLS")"

fresh
image 1.0.0 '["a","b","c"]'
QS_REBUILD=1 build
! grep -q '^tag .*:1.0.0 ' "$CALLS" &&
	ok "IL5 QS_REBUILD=1 reuses nothing" || fail "IL5: $(cat "$CALLS")"
