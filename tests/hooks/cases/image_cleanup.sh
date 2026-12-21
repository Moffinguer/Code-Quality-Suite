#!/usr/bin/env bash
# Case: an install of one suite version must not delete the images of another version that a
# registered repository still uses (7.2.1 bug: install.sh / qs_clean_old_images). Uses the fake
# docker of tests/hooks; no real image is ever touched.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015,SC1091
set -euo pipefail
. "$SUITE/tests/hooks/case-lib.sh"

# why: own docker store and own list of repositories, so the case is independent of the others
export FAKE_DOCKER_DIR="$T/ic-docker" QS_HOME="$T/ic-home"
mkdir -p "$FAKE_DOCKER_DIR" "$QS_HOME"
CUR="$(cat "$SUITE/VERSION")"
USED=4.2.1
UNUSED=3.0.0
LABELLED='{"labels": {"org.opencontainers.image.title": "code-quality-suite"}}'

# img_file TAG: print the path of the fake image file of TAG.
img_file() {
	local n="${1//\//_}"
	printf '%s/%s.json' "$FAKE_DOCKER_DIR" "${n//:/@}"
}

for t in "$USED" "$UNUSED" "base-$USED" "base-$UNUSED"; do
	printf '%s' "$LABELLED" >"$(img_file "code-quality-suite:$t")"
done

# repository A uses the old suite version, repository B gets the current one
cp -r "$SUITE" "$T/ic-old-suite"
echo "$USED" >"$T/ic-old-suite/VERSION"
git init -q -b main "$T/ic-a"
git init -q -b main "$T/ic-b"
QS_SKIP_IMAGE=1 "$T/ic-old-suite/install.sh" "$T/ic-a" >/dev/null 2>&1 || fail "install of $USED into A"
"$SUITE/install.sh" "$T/ic-b" >"$T/ic-out" 2>&1 || fail "install of $CUR into B: $(cat "$T/ic-out")"

[ -f "$(img_file "code-quality-suite:$USED")" ] && [ -f "$(img_file "code-quality-suite:base-$USED")" ] &&
	ok "IC1 the image of a version used by another repository survives the install" ||
	fail "IC1: $USED was deleted by the install of $CUR"
grep -q "kept code-quality-suite:$USED: used by .*ic-a" "$T/ic-out" &&
	ok "IC2 the install says which repository uses it" || fail "IC2: $(cat "$T/ic-out")"
[ ! -f "$(img_file "code-quality-suite:$UNUSED")" ] && [ ! -f "$(img_file "code-quality-suite:base-$UNUSED")" ] &&
	ok "IC3 a version nobody uses is still removed" || fail "IC3: $UNUSED stayed"
[ -f "$(img_file "code-quality-suite:$CUR")" ] && ok "IC4 the current image exists" || fail "IC4"
