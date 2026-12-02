# lucasCore: how we work

Project rules for every Claude session on this repository, including sessions in branch worktrees. CONTRIBUTING.md holds the parts
that apply to anyone; this file adds how the work is run on the development machine. This file stays out of the package
(`tools/build_ssimpkg.ps1`) and the USGS release copy (`tools/release-snapshot.sh`).

## Standing rules

- Ask before committing, pushing, tagging or publishing.
- Do not change a SyncroSim library while a run is active, and do not edit `src/` or `package.xml` in the registered package folder
  during a run (a registered folder runs live).
- Deleting library scenarios is permanent: ask first.

## Branches

- Each piece of work gets its own branch, named for what it does (`sea-level-ui`, `fire-severity-fix`), in its own worktree, so two
  sessions never edit the same files. Small fixes that ship with the work at hand stay on that work's branch.
- Note the branch on the to-do doc item it works on, so two sessions do not take the same item.
- When the work is done: bring the branch up to date with main (rebase, or merge main into it), run the unit tests its change
  touches, then fast-forward main to it. A GitHub pull request is optional, for a record of the change.
- Delete the branch and its worktree once it is merged.
- A release is cut only from main, after the work for it is merged and tested.

## Pages in Studio

Every new or changed input sheet gets a custom page in `ui/` (a `lucasCoreUI` view), never the plain SyncroSim grid. Follow the
existing pages (`FireOptionsView`, `ClimateOptionsView`, `MortalityClimateView`, `ProjectionClimateView`): choices in plain words,
a note giving the context a user needs to choose (what an option means, where a default comes from, its value in this library), and
settings shown in the user's terms (a percentage of a stated rate, not a bare number). Put the page's sheets in its `dataFeed` in
`package.xml` (`tests/unit-page-feeds.R`) and rebuild the DLL with `tools/build_ui.ps1` with Studio closed.

## The package SyncroSim runs on this machine

- Installed copies (`%LOCALAPPDATA%\SyncroSim\Packages\lucasCore\<version>`) are fixed snapshots of a release. A registered folder
  (`SyncroSim.PackageManager.exe --xinstall=<folder>`) runs that folder's scripts live; only one folder is registered at a time, so it
  is the pointer to the code under test.
- The plain-R unit tests (`tests/unit-*.R`) need no SyncroSim and run in any worktree.
- Before pointing SyncroSim at a branch's folder, or back, ask the user (Studio must be closed), and say which is active afterwards.
- A registered folder takes the version in its `package.xml`, and an installed copy of the same version must be removed first
  (`--remove=lucasCore --version=<v>`); put it back afterwards with `--finstall=releases/lucasCore-<v>.ssimpkg`.
- Studio opens a library with the package version recorded in it (`core_Package`), not the newest one: a library made with an
  older version keeps showing that version's pages. To try a branch, update a copy of a library to the branch's version. The
  console's `--update` does not follow a folder registration (it looks for `lucasCoreUI.dll` in the package repository), although
  Studio does.
- A library opened with a newer package is updated, and that cannot be undone. Test a branch on a copy of a library, never on the
  originals in `dev/libs`. Those libraries live only in the main checkout (they are gitignored), so a worktree has none of its own.

## Versions and library updates

- A new sheet, column or feature raises the minor version (2.4.0 to 2.5.0); a fix that leaves the library structure alone raises the
  patch (2.4.0 to 2.4.1). The version changes in `package.xml` when the release is cut, not on the branch.
- Every change to the library structure gets an update method in `ui/LucasCoreUpdates.cs`, tested on a copy of a library made with
  the previous release.
- Each change adds a line under Unreleased in `CHANGELOG.md`, and its User Guide section changes on the same branch, not afterwards.

## Release steps

1. Main holds the merged work; the unit tests pass and `tools/release-snapshot.sh --scan-only` is clean.
2. Version in `package.xml`, the CHANGELOG's Unreleased heading becomes the version and date; commit.
3. Build with `tools/build_ssimpkg.ps1` and copy `lucasCore-<version>.ssimpkg` into `releases/` (gitignored; holds every release).
4. Ask, then tag `v<version>`, push main and the tag, and publish the GitHub release with the package attached and the CHANGELOG
   section as its notes.
5. Sync the code.usgs.gov copy (`tools/release-snapshot.sh --sync=<release copy>`), or tell the user it is not synced.
6. Ask the user whether to update the libraries in `dev/libs` to the new version. Do not do it unasked, and not while a run is active.
7. Update the to-do doc (the Claude Doc "lucasCore to-do list") for what shipped.
