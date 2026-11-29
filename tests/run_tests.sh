#!/usr/bin/env bash
# Test bodies are single-quoted on purpose: check() evals them later.
# shellcheck disable=SC2016,SC2034
#
# run_tests.sh — end-to-end tests on the sample slide in examples/sample_data.
#
# Needs QuPath (set QUPATH_EXE or install it in a default location) and python3
# (standard library only). Set REQUIRE_QUPATH=1 to fail, not skip, when QuPath
# is missing (CI does this).
# Usage: tests/run_tests.sh            (about 20-30 s)
#
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${ROOT}/bin/run_export.sh"
TIF="${ROOT}/examples/sample_data/sample_data.ome.tif"
GEO="${ROOT}/examples/sample_data/annotations.geojson"
HELP="${ROOT}/tests/helpers.py"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
# m <manifest> <file> <column>: one manifest cell, looked up by column name
m() { python3 "$HELP" col "$@" 2>/dev/null; }

# ---- version strings agree ----
v="$("$RUN" --version | awk '{print $2}')"
check "version agrees: wrapper, Groovy, CITATION.cff, CHANGELOG, README" \
    'grep -q "TOOL_VERSION = '"'"'$v'"'"'" "$ROOT/scripts/export_multires_ROIs.groovy" &&
     grep -q "^version: $v\$" "$ROOT/CITATION.cff" &&
     grep -q "^## $v " "$ROOT/CHANGELOG.md" &&
     grep -q "(version $v)" "$ROOT/README.md"'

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
check "zero magnification fails before QuPath" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --magnifications 0,40 >"$TMP/o.log" 2>&1 && grep -q "greater than 0" "$TMP/o.log"'
check "zero --mpp-reference fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --mpp-reference 0 2>/dev/null'
check "zero --radius fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --radius 0 2>/dev/null'
check "--jpeg-quality above 1 fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --jpeg-quality 5 2>/dev/null'
check "bad --boundary-color fails before QuPath" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --boundary-color zzz >"$TMP/o.log" 2>&1 && grep -q "hex colour" "$TMP/o.log"'
check "bad boolean fails" '! "$RUN" "$TIF" "$GEO" "$TMP/x" --draw-boundary yes 2>/dev/null'
check "missing image fails" '! "$RUN" "$TMP/none.ome.tif" "$GEO" "$TMP/x" 2>/dev/null'
check "no output folder made on bad options" '[ ! -e "$TMP/x" ]'

# ---- QuPath runs ----
if ! "$RUN" "$TIF" "$GEO" "$TMP/probe" --magnifications 40 >"$TMP/probe.log" 2>&1; then
    if grep -q "QuPath executable not found" "$TMP/probe.log"; then
        if [ "${REQUIRE_QUPATH:-0}" = 1 ]; then
            bad "QuPath not found but REQUIRE_QUPATH=1"
        else
            echo "SKIP  QuPath runs: QuPath not found (set QUPATH_EXE)"
        fi
        echo "== ${pass} passed, ${fail} failed (QuPath tests not run)"
        [ "$fail" -eq 0 ]; exit
    fi
    bad "probe run (40x)"; cat "$TMP/probe.log"
    echo "== ${pass} passed, ${fail} failed (stopped: QuPath could not export the sample)"
    exit 1
fi

out="$TMP/a"; mf="$out/sample_data_manifest.csv"
"$RUN" "$TIF" "$GEO" "$out" --radius 100 --magnifications 10,40,100 >"$TMP/a.log" 2>&1
rc=$?
check "run exits 0" '[ "$rc" -eq 0 ]'
check "6 crops written (2 ROIs x 3 magnifications)" '[ "$(ls "$out"/*.png | wc -l | tr -d " ")" = 6 ]'
check "manifest has a header and 6 rows" '[ "$(wc -l < "$mf" | tr -d " ")" = 7 ]'
check "upsampled crop is named _upsampled" '[ -f "$out/sample_data_annotation_0_100x_upsampled.png" ] && [ ! -f "$out/sample_data_annotation_0_100x.png" ]'
check "40x is 0.25 um/px" '[ "$(m "$mf" sample_data_annotation_0_40x.png output_um_per_px)" = 0.25000 ]'
check "40x not upsampled" '[ "$(m "$mf" sample_data_annotation_0_40x.png upsampled)" = false ]'
check "100x marked upsampled" '[ "$(m "$mf" sample_data_annotation_0_100x_upsampled.png upsampled)" = true ]'
check "upsampling warning printed" 'grep -q "WARNING: 100x" "$TMP/a.log"'
check "FOV larger than the image is noted" 'm "$mf" sample_data_annotation_0_10x.png note | grep -q "larger than image"'
check "40x FOV is 500 um" '[ "$(m "$mf" sample_data_annotation_0_40x.png fov_width_um)" = 500.0 ]'
check "40x image really is 2000 x 2000 px" '[ "$(python3 "$HELP" size "$out/sample_data_annotation_0_40x.png")" = "2000 2000" ]'
check "manifest output size matches the file" '[ "$(m "$mf" sample_data_annotation_0_40x.png output_width_px)" = 2000 ]'
check "200 um circle (with its line) fits the 500 um 40x crop" '[ "$(m "$mf" sample_data_annotation_0_40x.png roi_outline_in_crop)" = true ]'
check "manifest records settings and versions" \
    '[ "$(m "$mf" sample_data_annotation_0_40x.png format_setting)" = "png_level=6 (lossless)" ] &&
     [ "$(m "$mf" sample_data_annotation_0_40x.png boundary_color)" = "#FFFF00" ] &&
     m "$mf" sample_data_annotation_0_40x.png source_image | grep -q "^sample_data" &&
     [ -n "$(m "$mf" sample_data_annotation_0_40x.png qupath_version)" ]'

# Circle wider than the crop: 2 x 150 um > 200 um FOV at 100x
out="$TMP/e"; mf="$out/sample_data_manifest.csv"
"$RUN" "$TIF" "$GEO" "$out" --radius 150 --magnifications 100 >"$TMP/e.log" 2>&1
check "circle wider than FOV: warning" 'grep -q "outline is cut off" "$TMP/e.log"'
check "circle wider than FOV: manifest says outline not in crop" \
    '[ "$(m "$mf" sample_data_annotation_0_100x_upsampled.png roi_outline_in_crop)" = false ]'

# Scale bar drawn to the right length: small crop (FOV 100 um at 40x = 400 px), so decoding is fast
out="$TMP/f"; mf="$out/sample_data_manifest.csv"
"$RUN" "$TIF" "$GEO" "$out" --magnifications 40 --fov-reference 4000 --draw-boundary false >"$TMP/f.log" 2>&1
f="sample_data_annotation_0_40x.png"
check "scale bar: 400 px crop gets a 25 um bar" '[ "$(m "$mf" $f scale_bar_um)" = 25 ]'
check "scale bar: drawn bar is 100 px (25 um / 0.25 um/px)" \
    'n="$(python3 "$HELP" bar "$out/$f")"; [ "$n" -ge 99 ] && [ "$n" -le 101 ]'

out="$TMP/b"
"$RUN" "$TIF" "$GEO" "$out" --magnifications 40,100 --allow-upsampling false --format jpg >"$TMP/b.log" 2>&1
check "--allow-upsampling false skips 100x" '[ -f "$out/sample_data_annotation_0_40x.jpg" ] && ! ls "$out"/*100x* >/dev/null 2>&1'

out="$TMP/c"; mf="$out/sample_data_manifest.csv"
"$RUN" "$TIF" "$GEO" "$out" --roi-mode original --crop-mode annotation --magnifications 20 --format tif \
    --add-scale-bar false >"$TMP/c.log" 2>&1
check "original shape + annotation crop + tif" '[ "$(ls "$out"/*.tif 2>/dev/null | wc -l | tr -d " ")" = 2 ]'
check "annotation crop keeps the whole outline" '[ "$(m "$mf" sample_data_annotation_0_20x.tif roi_outline_in_crop)" = true ]'
check "no scale bar -> empty scale_bar_um" '[ -z "$(m "$mf" sample_data_annotation_0_20x.tif scale_bar_um)" ]'

# Duplicate names: A, A, A_1 must give three different files
python3 - "$GEO" "$TMP/dup.geojson" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
f = d["features"]
f.append(json.loads(json.dumps(f[0])))
for feat, name in zip(f, ["A", "A", "A_1"]):
    feat["properties"]["name"] = name
json.dump(d, open(sys.argv[2], "w"))
PY
out="$TMP/g"
"$RUN" "$TIF" "$TMP/dup.geojson" "$out" --magnifications 40 >"$TMP/g.log" 2>&1
check "names A, A, A_1 give three different files" '[ "$(ls "$out"/*.png | wc -l | tr -d " ")" = 3 ]'

# An error found inside QuPath (here: a GeoJSON with no annotations) must give a non-zero exit code
echo '{"type":"FeatureCollection","features":[]}' > "$TMP/empty.geojson"
"$RUN" "$TIF" "$TMP/empty.geojson" "$TMP/d" >"$TMP/d.log" 2>&1
rc=$?
check "error inside QuPath gives non-zero exit and a message" '[ "$rc" -ne 0 ] && grep -q "no annotations with a shape" "$TMP/d.log"'

echo "== ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
