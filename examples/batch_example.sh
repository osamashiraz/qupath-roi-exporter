#!/usr/bin/env bash
#
# batch_example.sh — example of running run_export.sh across multiple samples.
#
# Replace the placeholder paths below with your own data locations, or adapt
# the loop to read sample folders from a text file. This assumes each sample
# folder holds an "H&E" subfolder with one *.ome.tif file and an "Annotations"
# subfolder with annotation.geojson. A sample that fails is reported and the
# loop moves on to the next one.
#
set -euo pipefail
shopt -s nullglob

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_EXPORT="${SCRIPT_DIR}/../bin/run_export.sh"

SAMPLE_ROOTS=(
    "/path/to/data/sample_01"
    "/path/to/data/sample_02"
    "/path/to/data/sample_03"
)

failed=()
for root in "${SAMPLE_ROOTS[@]}"; do
    tiffs=("${root}/H&E/"*.ome.tif "${root}/H&E/"*.ome.tiff)
    geojson="${root}/Annotations/annotation.geojson"
    output_dir="${root}/Annotations/roi_crops"

    if [ "${#tiffs[@]}" -ne 1 ]; then
        echo "SKIP ${root}: expected one .ome.tif in H&E/, found ${#tiffs[@]}" >&2
        failed+=("$root")
        continue
    fi

    if ! "$RUN_EXPORT" "${tiffs[0]}" "$geojson" "$output_dir" \
        --roi-mode circle \
        --radius 300 \
        --magnifications 20,40 \
        --format jpg \
        --jpeg-quality 0.95 \
        --draw-boundary true; then
        failed+=("$root")
    fi
done

if [ "${#failed[@]}" -gt 0 ]; then
    echo "Failed: ${failed[*]}" >&2
    exit 1
fi
