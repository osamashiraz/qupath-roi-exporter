# Changelog

## 0.1.3 — 2026-11-29

Documentation only; no change to the tool or its output.

- The README states that the tool takes any whole-slide OME-TIFF (H&E, other stains or immunofluorescence), tested on H&E;
  the input table and limitations match.
- Wording trimmed; the changelog and CONTRIBUTING no longer narrate the review process.

## 0.1.2 — 2026-11-29

Fixes from an independent review of 0.1.1. 43 end-to-end tests (`tests/run_tests.sh`), run on GitHub Actions with QuPath 0.7.0 on Linux.

- Default magnifications are now `10,20,40` (were `10,20,40,60,100,200`): above the scan's own pixel size a crop is only
  enlarged, and most H&E scans are about 40x.
- Crops finer than the scan are named `..._<mag>x_upsampled.<format>`, so the name says so after the file leaves the
  manifest. Test added.
- Warning when the ROI outline (including the drawn line's width) is cut off by the crop edge, e.g. a
  `--roi-mode circle` circle wider than the field of view; new manifest column `roi_outline_in_crop`. In
  `--crop-mode annotation` the crop is padded by half the line width so the outline is no longer clipped. The sample
  example uses a 90 µm radius so its circle fits at 100x. Tests added.
- Manifest records what a figure legend needs: format and its quality setting, outline colour and width, scale-bar
  position, the magnification and field-of-view constants, z and t, source image name and QuPath version. Test added.
- Scale bar: when no round length fits the crop, no bar is drawn (noted in the manifest) instead of a 1 µm bar that
  could be wider than the image. A test now measures the drawn bar in pixels.
- Annotations named `A`, `A`, `A_1` overwrote each other's files; names are now always unique. Test added.
- Numbers must be finite and greater than 0 (`--magnifications`, `--radius`, `--mpp-reference`, `--fov-reference`, widths and
  sizes), `--jpeg-quality` at most 1, `--boundary-color` six hex digits; all checked before QuPath starts. Tests added.
- macOS's built-in bash 3.2 printed an "unbound variable" error when QuPath was not found; fixed.
- Warning when pixels are not square (the tool uses their average).
- CI verifies the SHA-256 of the QuPath download and fails, instead of skipping, if QuPath is missing
  (`REQUIRE_QUPATH=1`). Tests look manifest columns up by name and check that all version strings agree.
- README: wording on magnification corrected (crops mimic the framing of a microscope view; they add no optical detail;
  enlarged crops look smoother, not sharper), new "For figures" section with a legend template, macOS QuPath path,
  longer Limitations, the graphical abstract is marked as a schematic, terms for the sample image. Removed an internal
  project name from the graphical abstract. QuPath tested with 0.7.0 only.
- `CITATION.cff` lists the QuPath paper's authors in full (an "et al." entry was read as an organisation).

## 0.1.1 — 2026-11-29

Zenodo version DOI 10.5281/zenodo.24664238. Fixes from a review of 0.1.0, a manifest of every crop, and tests. 25 end-to-end tests on the sample image
(`tests/run_tests.sh`), run on GitHub Actions with QuPath 0.7.0 on Linux.

- DOI badge showed a wrong number (`zenodo.1325661829`); it now shows the concept DOI 10.5281/zenodo.24663570.
- New: `<image>_manifest.csv` — one row per crop with output and scan pixel size, downsample, field of view, crop
  position, ROI centre, scale-bar length and tool version.
- New: warning when a magnification is finer than the scan (the crop is enlarged by interpolation); such crops are
  marked `upsampled` in the manifest. `--allow-upsampling false` skips them.
- Scale-bar label, margin and thickness now scale with the crop size (4.5%, 4.5% and 0.5% of the crop width) instead of
  fixed 24 / 20 / 8 px, which were hard to read on 2000 px crops. Pixel values can still be set with
  `--scale-bar-font-size`, `--scale-bar-margin` and `--scale-bar-thickness`. The label shows "µm" and "1 mm"
  (was "um" and "1.0 mm").
- Only annotations imported from the GeoJSON are exported; annotations already in the image, and detections or cells in
  the GeoJSON, are ignored. Two annotations with the same name no longer overwrite each other's files.
- `fixed_fov`: a field of view larger than the image is cropped to the image instead of starting at a negative
  position; an ROI moved off-centre near the edge is noted in the manifest.
- Option values are checked: an unknown `--roi-mode`, `--crop-mode`, `--format`, boolean or number stops with a message
  (a typo such as `circel` used to fall back to the original shape without a word). A flag with no value gives a clear
  error.
- Errors inside QuPath (and any failed crop) now give a non-zero exit code, so batch scripts notice them.
- `--help` prints only the usage text; new `--version`, `--boundary-color`, `--mpp-reference` and `--fov-reference`.
- `examples/batch_example.sh` handled image paths with spaces wrongly and stopped at the first failed sample; fixed.
- The sample example exports 40x and 100x; new sample annotations. Exported crops are no longer tracked in git; the
  README shows small JPG previews from `docs/img/`.
- README: magnification-equivalent explained, manifest columns, limitations, how to cite. `CITATION.cff` gains the DOI.
  Copyright holder in LICENSE changed to Osama Shiraz Shah.

## 0.1.0 — 2026-11-29

First release (Zenodo version DOI 10.5281/zenodo.24663571): command-line wrapper `bin/run_export.sh` and QuPath script
`scripts/export_multires_ROIs.groovy` that export annotated ROIs from an OME-TIFF at chosen magnifications, with ROI
outlines and scale bars.
