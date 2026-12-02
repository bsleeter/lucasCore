# Contributing

Questions, bug reports and suggestions are welcome as issues on this repository. Please say which version you ran, the SyncroSim and
ST-Sim versions, and the stage and message where it went wrong (each stage writes its checks to the `lucasCore_OutputValidation` sheet).

## Making a change

1. Work on a branch, one per piece of work, and open a merge request. It is merged to main once done, and releases are made only
   from main. A USGS release changes only through the review steps in USGS SM 502.11.
2. Add a line to [CHANGELOG.md](CHANGELOG.md) under Unreleased, and change the User Guide section it affects in the same branch.
3. Run the plain-R unit tests, which need no SyncroSim library:

   ```
   Rscript tests/unit-release.R
   ```

   Each `tests/unit-*.R` file runs the same way. Full-stage tests (`tests/phase*.R`) take minutes to an hour and need the national
   datasets; run those your change touches. The README's Test section describes both.
4. Every new input sheet gets a page in `ui/` with drop-downs and notes, never the plain grid: choices in plain words, and the
   context a user needs to choose (what an option means, where a default comes from). Every sheet a page reads must be in its
   `dataFeed` in `package.xml` (`tests/unit-page-feeds.R` checks this).
5. Rebuild `lucasCoreUI.dll` with `tools/build_ui.ps1` after changing `ui/`. Close SyncroSim Studio first, and do not edit `src/` or
   `package.xml` during a run, because a registered package folder runs live.
6. A change to the library structure (a new sheet or column) gets an update method in `ui/LucasCoreUpdates.cs`, tested on a copy of a
   library made with the previous release. Opening a library with a newer package updates it for good, so test on copies.

## Versions

A new sheet, column or feature raises the minor version (2.4.0 to 2.5.0); a fix that leaves the library structure alone raises the
patch (2.4.0 to 2.4.1). Each release is tagged `v<version>` and has the built `lucasCore-<version>.ssimpkg` attached.

## What not to commit

Machine paths, user names, keys or tokens, SyncroSim libraries and model outputs. Paths come from a script's own folder or an environment
variable (`LUCAS_DATA_HOME`). Check with `tools/release-snapshot.sh --scan-only` before pushing.

Contributions are released under the terms in [LICENSE.md](LICENSE.md).
