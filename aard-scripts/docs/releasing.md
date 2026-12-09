# Versioning and releases

aard-scripts is published as a GitHub Release: a `.mpackage` file plus its `.sha256` checksum, built by `.github/workflows/release.yml` when a tag is pushed. Nobody builds by hand for a release. aard-baseui, aard-inveq and aard-invclean are not released this way.

## Policy

- Versions: any session changing shipped behavior bumps the aard-scripts version in the packager only (pre-1.0: minor for a new feature/module/migration step, patch for fixes; no bump for docs/tests/tooling-only changes) and adds a CHANGELOG.md entry in the same commit. Code sessions never create tags or releases and never push tags.
- Releases are decided by the maintainer's chat advisor and executed by the user. A release happens only when: all tests pass, the user has run the Mudlet checklist and confirmed it, and the version is a milestone or contains a fix a tester would hit. Planned: no release for 0.2.x; first public beta v0.3.0-beta.1 after the invclean migration (Session C); 1.0.0 only after a multi-week beta without blocking bugs and real captures of the currently unverified invmon events (drop/sell, consume, vault, keyring).
- Tags: v<version>-beta.N (or -alpha.N/-rc.N) for pre-releases, v<version> for stable. The tag always follows the packager version (decided December 2026): a tester-relevant fix bumps the patch version and the next tag is, for example, `v0.3.1-beta.1`; the `-beta.N` number goes above 1 only when the same version is released again (for example after a bad build).
- aard-baseui is not part of releases.

### What this means in practice

- The version is `VERSION` in `aard-scripts/tools/packager.lua`, always plain `X.Y.Z`. The `-beta.N` part exists only in the tag; the workflow stamps it into the built package (`build.lua --version`), the source never carries it.
- A version bump and its `## [X.Y.Z] - YYYY-MM-DD` section in `aard-scripts/CHANGELOG.md` go in the same commit. Until then, changes are listed under `## [Unreleased]`; the bump renames that section.
- The workflow requires the tag's `X.Y.Z` to equal `VERSION`, and the tag always follows the packager version (decided): a fix made after `v0.3.0-beta.1` bumps the version to 0.3.1 (with its CHANGELOG section) and the next tag is `v0.3.1-beta.1`. `v0.3.0-beta.2` exists only when 0.3.0 itself is released again, for example after a bad build or a rebuild following a docs or tooling fix that leaves `VERSION` at 0.3.0.
- The release notes (`tools/notes.lua`) begin with the quick-start guide, `docs/guide.md` (the single source also used by `aard guide` and the root README.md), then the CHANGELOG section `## [<full tag version>]` if one exists, else `## [X.Y.Z]`, else the commit subjects touching `aard-scripts/` since the previous tag, then the install paragraph. `tools/release.lua` writes a preview to `aard-scripts/build/release-notes.md`.

## What the workflow does

`.github/workflows/release.yml`, on a pushed tag `v*`:

1. Checks out the repository with full history; installs `luajit`, `zip`, `unzip`, `xmllint`.
2. Runs every package's tests (aard-scripts, aard-inveq, aard-invclean, aard-baseui); any failure stops it.
3. Checks the tag: `v` + `X.Y.Z` with an optional `-alpha.N` / `-beta.N` / `-rc.N`; `X.Y.Z` must equal `VERSION` in `tools/packager.lua`; the tagged commit must be on `main`. Otherwise it stops with a message saying which.
4. Builds `luajit aard-scripts/tools/build.lua --version <X.Y.Z[-beta.N]>` → `aard-scripts/build/aard-scripts-<version>.mpackage`, then `sha256sum` → `aard-scripts-<version>.mpackage.sha256`. The installed package name (`mpackage` in `config.lua`) stays `aard-scripts`, so a new version replaces the old one in the Package Manager.
5. Writes the release notes with `luajit aard-scripts/tools/notes.lua <version> <owner/repo>` (guide + CHANGELOG section + install paragraph).
6. `gh release create <tag>` with the two files, title `aard-scripts <version>`, marked **pre-release** when the tag has a suffix.

`permissions: contents: write`, nothing else; it uses the built-in `GITHUB_TOKEN`, given only to the last step. `.github/workflows/test.yml` runs the same tests on every push to `main` and on pull requests, with read-only permissions.

## Cutting a beta, step by step

The user runs these; sessions never do.

1. Make sure the version and CHANGELOG are ready: `VERSION` in `aard-scripts/tools/packager.lua` is the version to release and `aard-scripts/CHANGELOG.md` has its `## [X.Y.Z] - date` section. The Mudlet checklist (`docs/mudlet.md`) has been run with a build of exactly this commit.
2. Pre-flight, from the repository root:
   ```bash
   luajit aard-scripts/tools/release.lua v0.3.0-beta.1
   ```
   It checks: clean working tree, on `main`, `main` = `origin/main` (it runs `git fetch origin`), all tests pass, a CHANGELOG entry for the version, the tag matches the version, the tag does not exist yet (locally or on origin), and the package builds with the tag's version. It changes no tracked file and tags nothing. When everything is `ok`, it prints the two commands of the next step.
3. Tag and push the tag:
   ```bash
   git tag -a v0.3.0-beta.1 -m "aard-scripts 0.3.0-beta.1"
   ```
   ```bash
   git push origin v0.3.0-beta.1
   ```
4. Watch **Actions → release** on GitHub (or `gh run watch`). When it is green, the release is under **Releases**, marked Pre-release, with `aard-scripts-0.3.0-beta.1.mpackage` and its `.sha256`.
5. Download the file from the release page and install it once in Mudlet (uninstall the old aard-scripts first) to confirm the published file is good: the Package Manager lists it as `aard-scripts`, `aard status` shows the version.

If the workflow fails before "Create the GitHub Release", nothing was published: fix the cause on `main`, then delete the tag (below) and tag again — the same tag name is fine, since nobody could have downloaded anything.

## Deleting a bad release and its tag

```bash
gh release delete v0.3.0-beta.1 --yes
```
```bash
git push origin --delete v0.3.0-beta.1
```
```bash
git tag -d v0.3.0-beta.1
```

`gh release delete` without `--cleanup-tag` keeps the tag, hence the second command. If testers may already have downloaded the bad file, do not reuse the tag name: fix it and publish the next number (`v0.3.0-beta.2`), so two different files never carry the same version.

## Rolling back to a previous release

Releases are never edited in place, so every published file stays downloadable.

- **For a user:** open **Releases**, pick the previous version, download its `.mpackage`; in Mudlet uninstall `aard-scripts` and install the older file. `aard-scripts-data/` (settings, drift log, recordings) is kept; a newer version's data files the older one does not know are ignored by it or must be moved aside — check that version's CHANGELOG for a migration note.
- **For the repository:** delete the bad release (above) or mark it as a pre-release so it is no longer shown as the newest, then fix forward on `main` with a new version. Do not move or re-point an existing tag.
