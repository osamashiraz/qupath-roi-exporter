# QuPath ROI Exporter

[![tests](https://github.com/osamashiraz/qupath-roi-exporter/actions/workflows/tests.yml/badge.svg)](https://github.com/osamashiraz/qupath-roi-exporter/actions/workflows/tests.yml)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24663570.svg)](https://doi.org/10.5281/zenodo.24663570)

Command-line tool for cropping multi-resolution regions of interest (ROIs) out of whole-slide OME-TIFF images using [QuPath](https://qupath.github.io/). Given a whole-slide OME-TIFF (H&E, other stains or immunofluorescence; tested on H&E, see [Limitations](#limitations)) and a matching GeoJSON annotation file, it exports crops around each annotation at the magnifications you specify (10x, 20x and 40x by default), with optional ROI boundary overlays and scale bars. Each run also writes a manifest CSV with the pixel size, field of view, position, drawing settings and software versions of every crop, which covers most of what a figure legend or methods section needs (see [For figures](#for-figures)).

"Magnification" here is a pixel size, not an optical magnification. By this tool's convention 40x means 0.25 µm per pixel and 10x means 1 µm per pixel. Resolution is limited by the original scan: a crop finer than the scan is enlarged and holds no extra detail (see [What "magnification" means here](#what-magnification-means-here)).

![Graphical abstract](docs/graphical_abstract.png)

*Schematic illustration of the workflow, not output of the tool. Real output is under [What you get](#what-you-get).*

## How it works

- `bin/run_export.sh` — the command-line entry point. Validates inputs,
  resolves the QuPath executable, and invokes QuPath's headless `script`
  command.
- `scripts/export_multires_ROIs.groovy` — the QuPath script that does the
  work: imports the GeoJSON annotations, optionally re-shapes them
  into fixed-radius circles, and exports crops at each requested
  magnification.
- `examples/single_file_example.sh` — runs the exporter on a single
  sample OME-TIFF / GeoJSON pair checked into the repo, so you can try the
  tool immediately after cloning with no external data needed.
- `examples/batch_example.sh` — example of looping the exporter over
  multiple samples.
- `examples/sample_data/` — a small (2 MB, 3000 × 3000 px) sample H&E
  OME-TIFF crop and matching GeoJSON annotations used by
  `single_file_example.sh`.
- `tests/run_tests.sh` — end-to-end tests on the sample image (about 30 s
  with QuPath installed); the same tests run on GitHub Actions.
- `tools/crop_sample_ome_tiff.groovy` — utility used to generate the sample
  OME-TIFF above by cropping a small pixel region out of a larger
  whole-slide image. Useful if you want to make your own small test dataset
  out of a large slide.

## Requirements

- **QuPath** — tested with 0.7.0 only (macOS, and Linux in CI); 0.5 and 0.6
  are untested. QuPath bundles its own Java runtime, so no separate JDK
  install is needed.
- **Bash** (macOS/Linux: preinstalled; Windows: via Git Bash or WSL — see
  below).
- Input OME-TIFF must have pixel size (microns-per-pixel) calibration
  metadata — this is required to compute magnification-equivalent
  downsamples.

## Installing QuPath

### macOS

1. Download the macOS build (`.pkg` or `.dmg`, matching your chip — Apple
   Silicon vs Intel) from the [QuPath releases page](https://qupath.github.io/).
2. Open the installer and drag `QuPath.app` into `/Applications`.
3. The executable used by this tool lives inside the app bundle at:
   ```
   /Applications/QuPath.app/Contents/MacOS/QuPath
   ```
   The file inside `Contents/MacOS/` may carry the version instead (e.g.
   `/Applications/QuPath.app/Contents/MacOS/QuPath-0.7.0-arm64`), and the app
   itself may be named `QuPath-0.7.0-arm64.app`. Check with
   `ls /Applications/QuPath*.app/Contents/MacOS/`. Auto-detection finds
   either form.
4. On first launch, macOS Gatekeeper may block the app — right-click
   `QuPath.app` in Finder and choose **Open** once to approve it.

### Linux

1. Download the Linux build (`.tar.xz`) from the
   [QuPath releases page](https://qupath.github.io/).
2. Extract it somewhere convenient, e.g.:
   ```bash
   mkdir -p ~/QuPath
   tar -xJf QuPath-v0.7.0-Linux.tar.xz -C ~/QuPath --strip-components=1
   ```
3. The executable is at:
   ```
   ~/QuPath/bin/QuPath
   ```
4. Make sure it's executable: `chmod +x ~/QuPath/bin/QuPath`

### Windows

1. Download the Windows build (`.msi`) from the
   [QuPath releases page](https://qupath.github.io/).
2. Run the installer (default install location is
   `C:\Program Files\QuPath\`).
3. This tool is a Bash script, so it needs a Bash environment on Windows —
   use one of:
   - **Git Bash** (installed with [Git for Windows](https://gitforwindows.org/)) — simplest option.
   - **WSL** (Windows Subsystem for Linux) — if you prefer a full Linux
     environment.
4. From Git Bash, the QuPath executable path uses forward slashes and a
   `/c/` drive prefix:
   ```
   /c/Program Files/QuPath/QuPath.exe
   ```

## Setting up the QuPath path

`run_export.sh` looks for QuPath in this order:

1. The `--qupath /path/to/QuPath` command-line flag (highest priority).
2. The `QUPATH_EXE` environment variable.
3. Common default install locations for your OS (auto-detected).

If QuPath is in a standard place (`/Applications` on macOS, `~/QuPath`,
`/opt` or `/usr/local` on Linux, `C:\Program Files` on Windows),
auto-detection finds it and you need no setup: run the Quickstart below to
check. Otherwise set `QUPATH_EXE` once in your shell profile.

**macOS** — the executable's name often carries the version, so look it up
first:
```bash
ls /Applications/QuPath*.app/Contents/MacOS/
# e.g. QuPath-0.7.0-arm64  ->  add to ~/.zshrc:
export QUPATH_EXE="/Applications/QuPath.app/Contents/MacOS/QuPath-0.7.0-arm64"
```

**Linux** — add to `~/.bashrc`:
```bash
export QUPATH_EXE="$HOME/QuPath/bin/QuPath"
```
Then reload: `source ~/.zshrc` or `source ~/.bashrc` (or open a new terminal).

**Windows (Git Bash)** — add to `~/.bashrc` or `~/.bash_profile`:
```bash
export QUPATH_EXE="/c/Program Files/QuPath/QuPath.exe"
```

To check it, run `./examples/single_file_example.sh`: if QuPath cannot be
found, the script says so (`--help` does not look for QuPath).

## Installation of this tool

```bash
git clone https://github.com/osamashiraz/qupath-roi-exporter.git
cd qupath-roi-exporter
chmod +x bin/run_export.sh examples/*.sh
```

No further build step is needed — `bin/run_export.sh` calls QuPath directly.

## Quickstart

Try it immediately on the sample dataset checked into the repo — no
external data needed:

```bash
./examples/single_file_example.sh
```

This exports crops at 40x and 100x from
`examples/sample_data/sample_data.ome.tif` using
`examples/sample_data/annotations.geojson` into
`examples/sample_data/roi_crops/`, together with
`sample_data_manifest.csv`. Open one of the PNGs to check that the ROI
boundary and scale bar are drawn — that confirms your QuPath install and
path setup both work. It takes a few seconds.

Expected messages: a warning that 100x is finer than the scan (so those
files end in `_upsampled`; see below), plus QuPath's own log lines and,
on some systems, `WARNING: Unknown module: javafx...` lines from Java. Those
are harmless.

To run the tests (about 30 s; needs `python3`, standard library only):

```bash
tests/run_tests.sh
```

## Usage

```bash
./bin/run_export.sh <ome_tiff> <geojson> <output_dir> [options]
```

### Required positional arguments

| Argument     | Description                                                 |
| ------------ | ----------------------------------------------------------- |
| `ome_tiff`   | Path to the OME-TIFF file                                   |
| `geojson`    | Path to the matching GeoJSON annotation file                |
| `output_dir` | Directory to write exported crops into (created if missing) |

### Optional flags

| Flag                                               | Default                                                       | Description                                                                                                                        |
| -------------------------------------------------- | ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `--roi-mode <original\|circle>` | `circle` | Use the annotation's original shape, or replace it with a fixed-radius circle centred on its centroid (the circle is not the drawn region; see below) |
| `--radius <microns>`                               | `250.0`                                                       | Circle radius, only used if `--roi-mode circle`                                                                                    |
| `--crop-mode <annotation\|fixed_fov>` | `fixed_fov` | Crop to the ROI's own bounding box, or to a fixed physical field of view centred on it (a smaller area at higher magnification; no extra optical detail) |
| `--magnifications <csv>` | `10,20,40` | Comma-separated magnifications to export, e.g. `20,40`. Values finer than the scan are enlarged and named `_upsampled` |
| `--format <png\|tif\|jpg>`                         | `png`                                                         | Output image format                                                                                                                |
| `--jpeg-quality <0.0-1.0>`                         | `0.95`                                                        | Only used if `--format jpg`                                                                                                        |
| `--tiff-compression <LZW\|Deflate\|NONE>`          | `LZW`                                                         | Only used if `--format tif`                                                                                                        |
| `--png-compression-level <0-9>`                    | `6`                                                           | Only used if `--format png`                                                                                                        |
| `--draw-boundary <true\|false>`                    | `true`                                                        | Draw the ROI boundary outline on exported crops                                                                                    |
| `--boundary-width <pixels>`                        | `3.0`                                                         | Boundary line width                                                                                                                |
| `--boundary-color <hex>` | `#FFFF00` | Boundary colour as six hex digits (yellow by default) |
| `--add-scale-bar <true\|false>`                    | `true`                                                        | Draw a scale bar on exported crops                                                                                                 |
| `--scale-bar-position <bottom-left\|bottom-right>` | `bottom-right`                                                | Scale bar placement                                                                                                                |
| `--scale-bar-font-size <pixels>` | 4.5% of the crop's shorter side (at least 10 px) | Scale-bar label size; by default it scales with the crop |
| `--scale-bar-margin <pixels>` | 4.5% of the shorter side (at least 4 px) | Distance of the bar from the image edge |
| `--scale-bar-thickness <pixels>` | 0.5% of the shorter side (at least 2 px) | Bar thickness |
| `--add-circle-to-hierarchy <true\|false>`          | `false`                                                       | Also add the generated circle ROI as a real annotation in the QuPath hierarchy                                                     |
| `--allow-upsampling <true\|false>` | `true` | `false` skips magnifications finer than the scan instead of enlarging them (see below) |
| `--mpp-reference <µm>` | `10.0` | µm per pixel = this ÷ magnification (0.25 µm/px at 40x) |
| `--fov-reference <µm>` | `20000` | Field of view in µm = this ÷ magnification (500 µm at 40x); `fixed_fov` mode only |
| `--qupath <path>`                                  | see [Setting up the QuPath path](#setting-up-the-qupath-path) | Path to the QuPath executable                                                                                                      |
| `--script <path>`                                  | `scripts/export_multires_ROIs.groovy`                         | Path to the Groovy script, if you want to override it                                                                              |
| `--version` | | Print the version and exit |

### Example

```bash
./bin/run_export.sh \
    /data/slide01.ome.tiff \
    /data/slide01.geojson \
    /data/out \
    --roi-mode circle \
    --radius 200 \
    --magnifications 10,20,40 \
    --format png \
    --draw-boundary true
```

### If QUPATH_EXE is not set

Pass the QuPath path on the command line:

```bash
./bin/run_export.sh <ome_tiff> <geojson> <output_dir> --qupath <path> [options]
```

See `examples/batch_example.sh` for looping this over multiple samples.


## What you get

For each annotation and magnification, one image named
`<image>_<annotation>_<mag>x.<format>`, or `<image>_<annotation>_<mag>x_upsampled.<format>`
when the crop is finer than the scan. Annotations are named by their
QuPath name, else by class and index (e.g. `Tumor_3`, `annotation_0`); a
repeated name gets a number added. Only annotations from the GeoJSON are
exported; detections and cells in the file are ignored.

`<image>_manifest.csv` has one row per crop:

| Column | Meaning |
| --- | --- |
| `file`, `annotation`, `magnification` | which crop |
| `output_um_per_px`, `native_um_per_px`, `downsample` | pixel size of the crop and of the scan; downsample < 1 means enlarged |
| `upsampled` | `true` when the crop is finer than the scan (no real extra detail) |
| `crop_mode`, `roi_mode`, `circle_radius_um` | settings used |
| `fov_width_um`, `fov_height_um` | physical size of the crop |
| `region_x_px` … `region_height_px` | crop position in full-resolution scan pixels |
| `output_width_px`, `output_height_px` | size of the written image |
| `roi_centroid_x_px`, `roi_centroid_y_px` | ROI centre in scan pixels |
| `scale_bar_um` | length of the drawn scale bar (empty if none was drawn) |
| `roi_outline_in_crop` | `false` when the ROI (e.g. a large circle) is cut off by the crop edge |
| `boundary_drawn`, `boundary_color`, `boundary_width_px`, `scale_bar_position` | what was drawn on the image |
| `format`, `format_setting` | file format and its JPEG quality / PNG level / TIFF compression |
| `mpp_reference`, `fov_reference` | the constants that define "magnification" and field of view for this run |
| `z`, `t` | plane and time point read |
| `source_image`, `qupath_version` | image name as QuPath reads it, and QuPath version |
| `note` | e.g. ROI near the image edge, so not centred |
| `tool_version` | version of this tool |

Output of `examples/single_file_example.sh` (reduced to 800 px for this page;
the full crops are 2000 px). The 100x crops are enlarged from a 0.237 µm/px
scan and are softer; the yellow circle (90 µm radius) fits inside the
200 µm field of view at 100x:

<table>
  <tr>
    <td align="center">
      <img src="docs/img/sample_roi0_40x.jpg" width="300" alt="ROI 0 at 40x"><br>
      <b>ROI 0 (40x)</b>
    </td>
    <td align="center">
      <img src="docs/img/sample_roi0_100x.jpg" width="300" alt="ROI 0 at 100x"><br>
      <b>ROI 0 (100x, enlarged from the scan)</b>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="docs/img/sample_roi1_40x.jpg" width="300" alt="ROI 1 at 40x"><br>
      <b>ROI 1 (40x)</b>
    </td>
    <td align="center">
      <img src="docs/img/sample_roi1_100x.jpg" width="300" alt="ROI 1 at 100x"><br>
      <b>ROI 1 (100x, enlarged from the scan)</b>
    </td>
  </tr>
</table>

## What "magnification" means here

- **Magnification-equivalent.** "Magnification" is this tool's name for a
  pixel size: µm per pixel = 10 ÷ magnification, so 10x = 1 µm/px,
  40x = 0.25 µm/px, 100x = 0.1 µm/px. Change the 10 with `--mpp-reference`
  if your lab defines 40x differently. The tool does not know which objective
  the slide was scanned with.
- **Field of view.** In `fixed_fov` mode the crop is a square of
  20000 ÷ magnification µm (2000 µm at 10x, 500 µm at 40x, 100 µm at 200x),
  centred on the ROI. With the default constants that makes each crop
  2000 × 2000 px (smaller if the field of view is larger than the image).
  Higher magnifications show a smaller area, which mimics the framing of a
  microscope view; they do not add optical detail beyond the scan. The 20000
  roughly matches a 20 mm eyepiece field; change it with `--fov-reference`.
- **Resampling.** Almost every crop is resampled from the scan. The sample
  image is 0.237 µm/px, close to the 0.25 µm/px this tool calls 40x, so even
  its 40x crop is reduced by about 5% (`downsample` 1.054 in the manifest).
- **Upsampling.** Any magnification finer than the scan is made by enlarging
  the scan's pixels by interpolation: the image looks larger and smoother but
  holds no extra detail. The tool prints a warning, adds `_upsampled` to the
  file name and marks the crop `upsampled = true` in the manifest;
  `--allow-upsampling false` skips such crops. For the sample image that is
  anything above about 42x.
- **Circles.** With `--roi-mode circle` (the default) the outline is a circle
  of `--radius` µm around the annotation's centroid, not the shape that was
  drawn: it can include unannotated tissue, and for a curved annotation the
  centroid can even lie outside it. If the circle is wider than the field of
  view (e.g. the default 250 µm radius at 60x and above), its outline is cut
  off: the tool warns and the manifest says `roi_outline_in_crop = false`.
- **Near the edge.** A crop is moved to stay inside the image, so an ROI near
  the edge is not centred (noted in the manifest). If the field of view is
  larger than the whole image, the crop is the whole image.

## For figures

- The outline and scale bar are drawn into the pixels and cover a little
  tissue (the outline about half its width on each side; the bar a corner).
  Move the bar with `--scale-bar-position`, or export clean crops with
  `--draw-boundary false --add-scale-bar false` and add them in your figure
  software using the manifest's pixel size.
- The saved images carry no pixel-size metadata; the manifest is the record.
  Keep it with the images.
- PNG and TIFF (LZW, Deflate or none) are lossless. JPEG is lossy: use it for
  previews, not for figures you measure from.
- Colours are as stored in the OME-TIFF: no stain normalisation and no colour
  profile is written.
- Suggested legend text, filled from the manifest: *"Crops exported with
  qupath-roi-exporter v`tool_version` (QuPath `qupath_version`) from a scan
  at `native_um_per_px` µm/px; shown at `output_um_per_px` µm/px
  (field of view `fov_width_um` µm). [For upsampled crops: enlarged from the
  scan by interpolation; no additional detail.] Outline: `roi_mode`
  [circle of `circle_radius_um` µm around the annotation centroid]. Scale bar
  `scale_bar_um` µm."* Add the scanner and objective yourself; the tool does
  not know them.

## Troubleshooting

- **"QuPath executable not found"** — set `QUPATH_EXE` (see above) or pass
  `--qupath /path/to/QuPath` explicitly.
- **"This image has no pixel size (MPP) metadata"** — open the image in
  QuPath and set pixel calibration manually (Image tab, double-click pixel
  size), or re-export the OME-TIFF with calibration metadata intact.
- **macOS Gatekeeper blocks QuPath on first run** — right-click the app in
  Finder and choose Open once; afterwards it launches normally, including
  from this script.
- **An option is rejected** — options are checked before QuPath starts, e.g.
  `--roi-mode` must be `original` or `circle` and numbers must be above 0.
  An error inside QuPath also makes the command exit with a non-zero code,
  so batch scripts can catch it.

## Limitations

- Tested on brightfield H&E OME-TIFFs with QuPath 0.7.0 (macOS, and Linux in
  CI). Other stains (IHC, special stains), fluorescence and multi-channel
  images (channel colours and display ranges are not handled), other QuPath
  versions and Windows are untested.
- Only the z-plane and time point of each ROI are read; there is no focus
  handling or extended depth of field.
- Magnifications are pixel sizes computed from the image's own calibration
  (see above). Wrong calibration metadata scales every bar and field of view
  by the same error; check the calibration against a known structure or a
  stage micrometer if in doubt. Non-square pixels are averaged (with a
  warning).
- Scanners differ: "40x" scans range from about 0.22 to 0.26 µm/px, and
  focus, stitching and compression artefacts in the scan are carried into
  the crops.
- The tests check file counts, image size, scale-bar length in pixels,
  manifest values and error handling on one sample image; the look of the
  drawn images is checked by eye.

## How to cite

Shah O. S. (2026). *qupath-roi-exporter: multi-resolution export of annotated regions from whole-slide images with QuPath* (version 0.1.3). Zenodo. https://doi.org/10.5281/zenodo.24663570

This DOI always points to the latest version; version 0.1.0 itself is https://doi.org/10.5281/zenodo.24663571.

Please also cite QuPath (Bankhead et al. 2017, below), which does all the image reading.
Changes between versions are in [CHANGELOG.md](CHANGELOG.md). GitHub shows a "Cite this repository" button from
[`CITATION.cff`](CITATION.cff).

## References

1. Bankhead P. et al. QuPath: Open source software for digital pathology image analysis. *Scientific Reports* 7, 16878 (2017). https://doi.org/10.1038/s41598-017-17204-5 — image reading, annotation import and region export.

## Acknowledgement

Claude Code (Anthropic) was used in parts of the development and testing of this package, to help make it reproducible and scalable.

## Data and licence

Code: MIT — see [LICENSE](LICENSE). QuPath (GPL-3.0) is called, not included.

The sample image in `examples/sample_data/` (a 3000 × 3000 px crop of an H&E section) is not covered by the MIT licence; it is included only to run the example and tests.
