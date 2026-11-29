#!/usr/bin/env bash
#
# run_export.sh — command-line wrapper for export_multires_ROIs.groovy
#
# Usage:
#   ./run_export.sh <ome_tiff> <geojson> <output_dir> [options]
#
# Required positional arguments:
#   <ome_tiff>    Path to the H&E OME-TIFF file
#   <geojson>     Path to the matching GeoJSON annotation file
#   <output_dir>  Directory to write exported crops into
#
# Optional flags (all have defaults matching the .groovy script's defaults):
#   --roi-mode <original|circle>       (default: circle)
#   --radius <microns>                 (default: 250.0)      [only used if --roi-mode circle]
#   --crop-mode <annotation|fixed_fov> (default: fixed_fov)
#   --magnifications <csv>             (default: 10,20,40)  [finer than the scan = upsampled]
#   --format <png|tif|jpg>             (default: png)
#   --jpeg-quality <0.0-1.0>           (default: 0.95)        [only used if --format jpg]
#   --tiff-compression <LZW|Deflate|NONE> (default: LZW)      [only used if --format tif]
#   --png-compression-level <0-9>      (default: 6)           [only used if --format png]
#   --draw-boundary <true|false>       (default: true)
#   --boundary-width <pixels>          (default: 3.0)
#   --add-scale-bar <true|false>       (default: true)
#   --scale-bar-position <bottom-left|bottom-right> (default: bottom-right)
#   --boundary-color <hex>             (default: #FFFF00, yellow; 6 hex digits)
#   --add-circle-to-hierarchy <true|false> (default: false)
#   --allow-upsampling <true|false>    (default: true)  [false skips magnifications finer than the scan]
#   --scale-bar-font-size <pixels>     (default: 4.5% of crop width)
#   --scale-bar-margin <pixels>        (default: 4.5% of crop width)
#   --scale-bar-thickness <pixels>     (default: 0.5% of crop width)
#   --mpp-reference <um>               (default: 10.0; um/px = this / magnification, 0.25 at 40x)
#   --fov-reference <um>               (default: 20000; FOV um = this / magnification, 500 at 40x)
#   --qupath <path>                    Path to QuPath executable
#                                       (default: $QUPATH_EXE env var if set, else auto-detected
#                                       common install location for your OS — see README.md)
#   --script <path>                    Path to the .groovy script
#                                       (default: ../scripts/export_multires_ROIs.groovy, next to this file)
#
#   -h, --help                         Show this help
#   --version                          Show the version
#
# Output: one image per annotation and magnification, plus <image>_manifest.csv
# (pixel size, field of view, position and scale-bar length of every crop).
#
# Example:
#   ./run_export.sh /data/slide01.ome.tiff /data/slide01.geojson /data/out \
#       --roi-mode circle --radius 200 --magnifications 20,40 --format png
#
# QuPath executable resolution order:
#   1. --qupath <path> flag
#   2. $QUPATH_EXE environment variable
#   3. Common per-OS default install locations (see README.md for details)
#
set -euo pipefail

VERSION="0.1.2"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# ---- Defaults ----
ROI_MODE="circle"
RADIUS="250.0"
CROP_MODE="fixed_fov"
MAGNIFICATIONS="10,20,40"
FORMAT="png"
JPEG_QUALITY="0.95"
TIFF_COMPRESSION="LZW"
PNG_COMPRESSION_LEVEL="6"
DRAW_BOUNDARY="true"
BOUNDARY_WIDTH="3.0"
ADD_SCALE_BAR="true"
SCALE_BAR_POSITION="bottom-right"
ADD_CIRCLE_TO_HIERARCHY="false"
BOUNDARY_COLOR="#FFFF00"
ALLOW_UPSAMPLING="true"
SCALE_BAR_FONT_SIZE=""     # empty = scale with crop size
SCALE_BAR_MARGIN=""
SCALE_BAR_THICKNESS=""
MPP_REFERENCE="10.0"
FOV_REFERENCE="20000.0"
QUPATH_EXE="${QUPATH_EXE:-}"
GROOVY_SCRIPT="${PACKAGE_ROOT}/scripts/export_multires_ROIs.groovy"

# ---- Auto-detect QuPath if not set via env var ----
find_qupath_auto() {
    local candidates=()
    case "$(uname -s)" in
        Darwin)
            # The executable inside Contents/MacOS is not always named "QuPath" —
            # e.g. "QuPath-0.7.0-arm64.app" contains "QuPath-0.7.0-arm64". Take
            # whatever single executable file is actually in there.
            while IFS= read -r -d '' app; do
                local macos_dir="$app/Contents/MacOS"
                if [ -d "$macos_dir" ]; then
                    while IFS= read -r -d '' exe; do
                        candidates+=("$exe")
                    done < <(find "$macos_dir" -maxdepth 1 -type f -perm -u+x -print0 2>/dev/null)
                fi
            done < <(find /Applications -maxdepth 1 -iname "QuPath*.app" -print0 2>/dev/null)
            ;;
        Linux)
            candidates+=(
                "$HOME/QuPath/bin/QuPath"
                "/opt/QuPath/bin/QuPath"
                "/usr/local/QuPath/bin/QuPath"
            )
            while IFS= read -r -d '' bin; do
                candidates+=("$bin")
            done < <(find "$HOME" /opt /usr/local -maxdepth 4 -iname "QuPath" -type f -print0 2>/dev/null)
            ;;
        MINGW*|MSYS*|CYGWIN*)
            candidates+=(
                "/c/Program Files/QuPath/QuPath.exe"
                "/c/Program Files/QuPath.app/QuPath.exe"
            )
            while IFS= read -r -d '' exe; do
                candidates+=("$exe")
            done < <(find "/c/Program Files" -maxdepth 3 -iname "QuPath.exe" -print0 2>/dev/null)
            ;;
    esac
    # ${arr[@]+...} keeps macOS's bash 3.2 quiet under `set -u` when the list is empty
    for c in ${candidates[@]+"${candidates[@]}"}; do
        if [ -x "$c" ]; then
            echo "$c"
            return 0
        fi
    done
    return 1
}

if [ -z "$QUPATH_EXE" ]; then
    QUPATH_EXE="$(find_qupath_auto || true)"
fi

usage() {
    # Print the comment block at the top of this file (up to `set -euo pipefail`)
    sed -n '2,/^set -euo pipefail/p' "${BASH_SOURCE[0]}" | grep '^#' | sed 's/^# \{0,1\}//'
    exit "${1:-1}"
}

# Every flag takes a value; stop with a clear message if it is missing
need_value() {
    if [ "$#" -lt 2 ] || [ -z "$2" ] || [[ "$2" == --* ]]; then
        echo "ERROR: $1 needs a value." >&2
        exit 1
    fi
}

check_choice() {   # check_choice <flag> <value> <allowed...>
    local flag="$1" value="$2"; shift 2
    local a
    for a in "$@"; do [ "$value" = "$a" ] && return 0; done
    echo "ERROR: $flag must be one of: $* (got '$value')." >&2
    exit 1
}

check_number() {   # check_number <flag> <value> [max]  -- a number > 0 (and <= max if given)
    if ! [[ "$2" =~ ^[0-9]*\.?[0-9]+$ ]] || ! awk -v v="$2" 'BEGIN { exit !(v > 0) }'; then
        echo "ERROR: $1 must be a number greater than 0 (got '$2')." >&2
        exit 1
    fi
    if [ -n "${3:-}" ] && ! awk -v v="$2" -v m="$3" 'BEGIN { exit !(v <= m) }'; then
        echo "ERROR: $1 must be at most $3 (got '$2')." >&2
        exit 1
    fi
}

# ---- Required positional args ----
case "${1:-}" in
    -h|--help) usage 0 ;;
    --version) echo "qupath-roi-exporter ${VERSION}"; exit 0 ;;
esac
if [ "$#" -lt 3 ]; then
    echo "ERROR: missing required arguments." >&2
    usage
fi

OME_TIFF="$1"; shift
GEOJSON="$1"; shift
OUTPUT_DIR="$1"; shift

# ---- Parse optional flags ----
while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help) usage 0 ;;
        --*) need_value "$@" ;;
        *) echo "ERROR: unexpected argument '$1' (options start with --)." >&2; usage ;;
    esac
    case "$1" in
        --roi-mode) ROI_MODE="$2" ;;
        --radius) RADIUS="$2" ;;
        --crop-mode) CROP_MODE="$2" ;;
        --magnifications) MAGNIFICATIONS="$2" ;;
        --format) FORMAT="$2" ;;
        --jpeg-quality) JPEG_QUALITY="$2" ;;
        --tiff-compression) TIFF_COMPRESSION="$2" ;;
        --png-compression-level) PNG_COMPRESSION_LEVEL="$2" ;;
        --draw-boundary) DRAW_BOUNDARY="$2" ;;
        --boundary-width) BOUNDARY_WIDTH="$2" ;;
        --boundary-color) BOUNDARY_COLOR="$2" ;;
        --add-scale-bar) ADD_SCALE_BAR="$2" ;;
        --scale-bar-position) SCALE_BAR_POSITION="$2" ;;
        --scale-bar-font-size) SCALE_BAR_FONT_SIZE="$2" ;;
        --scale-bar-margin) SCALE_BAR_MARGIN="$2" ;;
        --scale-bar-thickness) SCALE_BAR_THICKNESS="$2" ;;
        --add-circle-to-hierarchy) ADD_CIRCLE_TO_HIERARCHY="$2" ;;
        --allow-upsampling) ALLOW_UPSAMPLING="$2" ;;
        --mpp-reference) MPP_REFERENCE="$2" ;;
        --fov-reference) FOV_REFERENCE="$2" ;;
        --qupath) QUPATH_EXE="$2" ;;
        --script) GROOVY_SCRIPT="$2" ;;
        *) echo "ERROR: unknown option '$1'" >&2; usage ;;
    esac
    shift 2
done

# ---- Check option values before starting QuPath (QuPath checks them again) ----
check_choice --roi-mode "$ROI_MODE" original circle
check_choice --crop-mode "$CROP_MODE" annotation fixed_fov
check_choice --format "$FORMAT" png tif jpg
check_choice --tiff-compression "$TIFF_COMPRESSION" LZW Deflate NONE
check_choice --scale-bar-position "$SCALE_BAR_POSITION" bottom-left bottom-right
for pair in "--draw-boundary:$DRAW_BOUNDARY" "--add-scale-bar:$ADD_SCALE_BAR" \
            "--add-circle-to-hierarchy:$ADD_CIRCLE_TO_HIERARCHY" "--allow-upsampling:$ALLOW_UPSAMPLING"; do
    check_choice "${pair%%:*}" "${pair#*:}" true false
done
check_number --radius "$RADIUS"
check_number --boundary-width "$BOUNDARY_WIDTH"
check_number --jpeg-quality "$JPEG_QUALITY" 1
check_number --mpp-reference "$MPP_REFERENCE"
check_number --fov-reference "$FOV_REFERENCE"
for pair in "--scale-bar-font-size:$SCALE_BAR_FONT_SIZE" "--scale-bar-margin:$SCALE_BAR_MARGIN" \
            "--scale-bar-thickness:$SCALE_BAR_THICKNESS"; do
    if [ -n "${pair#*:}" ]; then check_number "${pair%%:*}" "${pair#*:}"; fi
done
if ! [[ "$PNG_COMPRESSION_LEVEL" =~ ^[0-9]$ ]]; then
    echo "ERROR: --png-compression-level must be 0-9 (got '$PNG_COMPRESSION_LEVEL')." >&2
    exit 1
fi
if ! [[ "$MAGNIFICATIONS" =~ ^[0-9.]+(,[0-9.]+)*$ ]]; then
    echo "ERROR: --magnifications must be comma-separated numbers, e.g. 10,20,40 (got '$MAGNIFICATIONS')." >&2
    exit 1
fi
IFS=',' read -r -a _mags <<< "$MAGNIFICATIONS"
for m in "${_mags[@]}"; do check_number --magnifications "$m"; done
if ! [[ "$BOUNDARY_COLOR" =~ ^#?[0-9A-Fa-f]{6}$ ]]; then
    echo "ERROR: --boundary-color must be a hex colour such as #FFFF00 (got '$BOUNDARY_COLOR')." >&2
    exit 1
fi

# ---- Validate inputs ----
if [ ! -f "$OME_TIFF" ]; then
    echo "ERROR: OME-TIFF not found: $OME_TIFF" >&2
    exit 1
fi
if [ ! -f "$GEOJSON" ]; then
    echo "ERROR: GeoJSON not found: $GEOJSON" >&2
    exit 1
fi
if [ -z "$QUPATH_EXE" ] || [ ! -x "$QUPATH_EXE" ]; then
    echo "ERROR: QuPath executable not found${QUPATH_EXE:+ or not executable: $QUPATH_EXE}." >&2
    echo "       Fix this by either:" >&2
    echo "         1. Passing the path explicitly:  --qupath /path/to/QuPath" >&2
    echo "         2. Setting the QUPATH_EXE environment variable (see README.md)" >&2
    exit 1
fi
if [ ! -f "$GROOVY_SCRIPT" ]; then
    echo "ERROR: Groovy script not found: $GROOVY_SCRIPT" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"

echo "qupath-roi-exporter ${VERSION} - running QuPath export:"
echo "  Image:      $OME_TIFF"
echo "  GeoJSON:    $GEOJSON"
echo "  Output:     $OUTPUT_DIR"
echo "  ROI mode:   $ROI_MODE (radius=${RADIUS}um)"
echo "  Crop mode:  $CROP_MODE"
echo "  Magnifications: $MAGNIFICATIONS"
echo "  Format:     $FORMAT"
echo ""

"$QUPATH_EXE" script "$GROOVY_SCRIPT" \
    -i "$OME_TIFF" \
    -a "geojson=${GEOJSON}" \
    -a "output=${OUTPUT_DIR}" \
    -a "roiMode=${ROI_MODE}" \
    -a "radiusMicrons=${RADIUS}" \
    -a "cropMode=${CROP_MODE}" \
    -a "magnifications=${MAGNIFICATIONS}" \
    -a "format=${FORMAT}" \
    -a "jpegQuality=${JPEG_QUALITY}" \
    -a "tiffCompression=${TIFF_COMPRESSION}" \
    -a "pngCompressionLevel=${PNG_COMPRESSION_LEVEL}" \
    -a "drawBoundary=${DRAW_BOUNDARY}" \
    -a "boundaryWidthPx=${BOUNDARY_WIDTH}" \
    -a "addScaleBar=${ADD_SCALE_BAR}" \
    -a "scaleBarPosition=${SCALE_BAR_POSITION}" \
    -a "addCircleToHierarchy=${ADD_CIRCLE_TO_HIERARCHY}" \
    -a "boundaryColor=${BOUNDARY_COLOR}" \
    -a "allowUpsampling=${ALLOW_UPSAMPLING}" \
    -a "mppReferenceConstant=${MPP_REFERENCE}" \
    -a "fovReferenceConstant=${FOV_REFERENCE}" \
    -a "scaleBarFontSize=${SCALE_BAR_FONT_SIZE}" \
    -a "scaleBarMarginPx=${SCALE_BAR_MARGIN}" \
    -a "scaleBarThicknessPx=${SCALE_BAR_THICKNESS}"

echo ""
echo "Done. Check ${OUTPUT_DIR} for exported images and the *_manifest.csv."
