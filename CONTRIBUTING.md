# Contributing

Thank you for using qupath-roi-exporter. Bug reports, questions and suggestions are welcome as GitHub issues.

- **Bugs**: use the bug report form; include `bin/run_export.sh --version`, your QuPath version, the command you ran
  and, if a crop looks wrong, its row from the manifest CSV. Use public or made-up data only: no patient, sample or
  unpublished data, no private paths.
- **Code**: fork, make a branch, add a test to `tests/run_tests.sh` for the change, run it and
  `pre-commit run --all-files`, and open a pull request. Add a line to `CHANGELOG.md`.
- **Data in the repository**: only public data sets (with their licence) or small synthetic files.
