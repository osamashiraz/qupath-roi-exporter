#!/usr/bin/env bash
# Test bodies are single-quoted on purpose: check() evals them later.
# shellcheck disable=SC2016,SC2034
#
# run_tests.sh — end-to-end tests on the sample slide in examples/sample_data.
#
# Needs QuPath (set QUPATH_EXE or install it in a default location).
# Usage: tests/run_tests.sh            (about 30 s)
#
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${ROOT}/bin/run_export.sh"
TIF="${ROOT}/examples/sample_data/sample_data.ome.tif"
GEO="${ROOT}/examples/sample_data/annotations.geojson"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# ---- wrapper checks (no QuPath needed) ----
check "--version prints the version" '"$RUN" --version | grep -q "^qupath-roi-exporter [0-9]"'
check "--help exits 0 and shows usage" '"$RUN" --help | grep -q "Usage:"'
check "--help shows only the header" '! "$RUN" --help | grep -q -- "---- Defaults"'
check "missing positional args fail" '! "$RUN" >/dev/null 2>&1'
check "flag without a value fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --radius 2>/dev/null'
check "flag followed by another flag fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --radius --format png 2>/dev/null'
check "bad --roi-mode fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --roi-mode circel 2>/dev/null'
check "bad --crop-mode fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --crop-mode fov 2>/dev/null'
check "bad --format fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --format gif 2>/dev/null'
check "bad --magnifications fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --magnifications 20x,40x 2>/dev/null'
check "bad boolean fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --draw-boundary yes 2>/dev/null'
check "missing image fails" '! "$RUN" "$TMP/none.ome.tif" "$GEO" "$TMP/x" 2>/dev/null'

# ---- QuPath runs ----
if ! "$RUN" "$TIF" "$GEO" "$TMP/probe" --magnifications 40 >"$TMP/probe.log" 2>&1; then
    if grep -q "QuPath executable not found" "$TMP/probe.log"; then
        echo "SKIP  QuPath runs: QuPath not found (set QUPATH_EXE)"
        echo "== ${pass} passed, ${fail} failed (QuPath tests skipped)"
        [ "$fail" -eq 0 ]; exit
    fi
    bad "probe run (40x)"; cat "$TMP/probe.log"
fi

out="$TMP/a"
"$RUN" "$TIF" "$GEO" "$out" --radius 100 --magnifications 10,40,100 >"$TMP/a.log" 2>&1
rc=$?
check "default run exits 0" '[ "$rc" -eq 0 ]'
check "6 crops written (2 ROIs x 3 magnifications)" '[ "$(ls "$out"/*.png | wc -l | tr -d " ")" = 6 ]'
check "manifest has a header and 6 rows" '[ "$(wc -l < "$out/sample_data_manifest.csv" | tr -d " ")" = 7 ]'
check "manifest: 40x is 0.25 um/px" 'grep -q "^sample_data_annotation_0_40x.png,annotation_0,40,0.25000," "$out/sample_data_manifest.csv"'
check "manifest: 100x marked upsampled" 'grep "_100x.png" "$out/sample_data_manifest.csv" | grep -q ",true,"'
check "manifest: 40x not upsampled" 'grep "_40x.png" "$out/sample_data_manifest.csv" | grep -q ",false,"'
check "upsampling warning printed" 'grep -q "WARNING: 100x" "$TMP/a.log"'
check "FOV larger than the image is noted" 'grep "_10x.png" "$out/sample_data_manifest.csv" | grep -q "larger than image"'
check "40x crop is 2000 px wide (500 um / 0.25 um/px)" 'grep "_40x.png" "$out/sample_data_manifest.csv" | head -1 | cut -d, -f17 | grep -qx 2000'

out="$TMP/b"
"$RUN" "$TIF" "$GEO" "$out" --magnifications 40,100 --allow-upsampling false --format jpg >"$TMP/b.log" 2>&1
check "--allow-upsampling false skips 100x" '[ -f "$out/sample_data_annotation_0_40x.jpg" ] && [ ! -f "$out/sample_data_annotation_0_100x.jpg" ]'

out="$TMP/c"
"$RUN" "$TIF" "$GEO" "$out" --roi-mode original --crop-mode annotation --magnifications 20 --format tif \
    --add-scale-bar false >"$TMP/c.log" 2>&1
check "original shape + annotation crop + tif" '[ "$(ls "$out"/*.tif 2>/dev/null | wc -l | tr -d " ")" = 2 ]'
check "no scale bar -> empty scale_bar_um" '[ -z "$(sed -n 2p "$out/sample_data_manifest.csv" | cut -d, -f21)" ]'

# A Groovy-side error must give a non-zero exit code (bypass the wrapper's own checks)
check "error inside QuPath gives non-zero exit" \
    '! "$RUN" "$TIF" "$GEO" "$TMP/d" --boundary-color notacolour >/dev/null 2>&1'

echo "== ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
