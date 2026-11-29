#!/usr/bin/env bash
#
# single_file_example.sh — example of running run_export.sh on a single
# sample OME-TIFF / GeoJSON pair.
#
# Uses the small sample image checked into examples/sample_data/ (a
# 3000 x 3000 px H&E crop at 0.237 um/px, made with
# tools/crop_sample_ome_tiff.groovy) so this runs right after cloning the
# repo, with no external data. Crops and a manifest CSV go to
# examples/sample_data/roi_crops/ (not tracked by git).
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_EXPORT="${SCRIPT_DIR}/../bin/run_export.sh"
SAMPLE_DIR="${SCRIPT_DIR}/sample_data"

"$RUN_EXPORT" \
    "${SAMPLE_DIR}/sample_data.ome.tif" \
    "${SAMPLE_DIR}/annotations.geojson" \
    "${SAMPLE_DIR}/roi_crops" \
    --roi-mode circle \
    --radius 100 \
    --magnifications 40,100 \
    --format png
