# Changelog

## 0.1.1 — 2026-11-29

Fixes from a review of 0.1.0, a manifest of every crop, and tests. 25 end-to-end tests on the sample image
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
