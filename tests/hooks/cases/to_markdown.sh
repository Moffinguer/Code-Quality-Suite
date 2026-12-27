#!/usr/bin/env bash
# Case: scripts/to-markdown.sh: names with spaces and accents, --out, --force, never overwriting,
# a failure leaves no file, the image is built once, and the container is closed (no network, no
# mount, no privileges, limits). A stub docker runs converter/convert.py with the Python of the host.
# Runs under tests/hooks/run.sh, which exports SUITE, T and the isolated HOME / git settings.
# why: every check is written `cond && ok "..." || fail "..."`, and ok never fails
# shellcheck disable=SC2015
set -uo pipefail
: "${SUITE:?run the cases through tests/hooks/run.sh}"
. "$SUITE/tests/hooks/case-lib.sh"
. "$SUITE/scripts/qs-common.sh"

W="$T/md"
mkdir -p "$W/bin" "$W/docs de año" "$W/built"
PY="$(qs_python)" || fail "no python on the host"
cat >"$W/bin/docker" <<'STUB'
#!/usr/bin/env bash
# docker stub: info, image inspect, build and run (which executes the converter on the host).
printf '%s\n' "$*" >>"$MD_W/calls"
case "$1" in
info) exit 0 ;;
image) [ -f "$MD_W/built/${3/:/_}" ] ;;
build)
	while [ "$1" != -t ]; do shift; done
	touch "$MD_W/built/${2/:/_}"
	;;
run)
	exec "$MD_PY" -I "$MD_CONVERT" "${!#}"
	;;
*) exit 1 ;;
esac
STUB
chmod +x "$W/bin/docker"
MD_CONVERT="$SUITE/converter/convert.py"
! command -v cygpath >/dev/null 2>&1 || MD_CONVERT="$(cygpath -m "$MD_CONVERT")"
export MD_W="$W" MD_PY="$PY" MD_CONVERT

# md ARGUMENT...: run the script with the stub docker. Returns: its status; output in $W/log.
md() { PATH="$W/bin:$PATH" bash "$SUITE/scripts/to-markdown.sh" "$@" >"$W/log" 2>&1; }

D="$W/docs de año"
printf 'nombre,año\nJosé,1\n' >"$D/lista de niños.CSV"
md "$D/lista de niños.CSV" && grep -qxF '| José | 1 |' "$D/lista de niños.CSV.md" &&
	ok "a name with spaces and accents is converted beside it" || fail "convert: $(cat "$W/log")"

printf 'mine\n' >"$D/lista de niños.CSV.md"
! md "$D/lista de niños.CSV" && [ "$(cat "$D/lista de niños.CSV.md")" = mine ] && grep -q -- '--force' "$W/log" &&
	ok "an existing file is not overwritten" || fail "overwrite: $(cat "$W/log")"
md --force "$D/lista de niños.CSV" && grep -q 'José' "$D/lista de niños.CSV.md" &&
	ok "--force replaces it" || fail "force: $(cat "$W/log")"

(cd "$D" && md --out "../salida ñ" -- "lista de niños.CSV") && [ -f "$W/salida ñ/lista de niños.CSV.md" ] &&
	ok "--out with relative paths" || fail "out: $(cat "$W/log")"

mkdir -p "$W/a" "$W/b"
printf 'first\n' >"$W/a/x.txt"
printf 'second\n' >"$W/b/x.txt"
! md --force --out "$W/both" "$W/a/x.txt" "$W/b/x.txt" && [ "$(cat "$W/both/x.txt.md")" = first ] &&
	ok "two files of one name do not replace each other in --out" || fail "same name: $(cat "$W/log")"

printf '\0\1' >"$W/a/bin.txt"
! md "$W/a/bin.txt" "$W/a/x.txt" && [ ! -e "$W/a/bin.txt.md" ] && [ -f "$W/a/x.txt.md" ] &&
	[ -z "$(find "$W/a" -name '.to-markdown.*')" ] && grep -q 'binary' "$W/log" &&
	ok "a refused file leaves nothing and the others are converted" || fail "refused: $(cat "$W/log")"

[ "$(grep -c '^build ' "$W/calls")" = 1 ] && ok "the image is built on the first use only" ||
	fail "builds: $(grep -c '^build ' "$W/calls")"
run="$(grep '^run ' "$W/calls" | sed -n 1p)"
for flag in '--network none' '--read-only' '--cap-drop ALL' '--security-opt no-new-privileges' \
	'--user 65534:65534' '--memory 1g' '--log-driver none' ' 120 csv'; do
	case "$run" in *"$flag"*) ;; *) fail "the container runs without $flag: $run" ;; esac
done
case " $run " in *" -v "* | *" --volume"* | *" --mount"*) fail "the container mounts a folder: $run" ;; esac
grep -q '^ENTRYPOINT .*timeout -s KILL' "$SUITE/converter/Dockerfile" || fail "the image has no time limit"
ok "the container is closed: no network, no mount, no privileges, limits"
