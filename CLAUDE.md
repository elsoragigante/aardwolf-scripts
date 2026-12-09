# Aardwolf-scripts: conventions for every session

Mudlet (Lua) scripts for the MUD Aardwolf. Each family's own `CLAUDE.md` adds its details; this file holds the rules they share.

## Layout
- One folder per script family, named `aard-<name>` (for example `aard-inveq/`). Work inside the family you were asked about; don't touch the others.
- Each family builds one self-contained installable (a Mudlet package, `aard-<name>.mpackage`). No family depends on another one or on files outside its package.
- Nothing else lives at the root besides this file, `README.md`, `.gitignore` and `.github/workflows/` (CI: `test.yml`, `release.yml`, added at the user's request). Ask before adding anything here.

## Names
- Each family picks one unique prefix (aard-inveq uses `inveq`) and uses it for everything Mudlet can see: the global table, aliases, event handler names, settings and data folders (`<profile>/aard-<name>-data/`). Two families never share a prefix. Any exception (an alias the user asked for by name) is written down in the family's `CLAUDE.md`.

## Code and tests
- Pure Lua 5.1 (what Mudlet embeds) in `src/<prefix>/`: parsing and decisions, no Mudlet APIs, so it runs and is tested outside Mudlet.
- Mudlet glue in `mudlet/`: wiring only. Everything it creates is removed on uninstall.
- Tests: `luajit aard-<name>/tests/run.lua`, plain Lua with no frameworks. All tests pass before a commit.
- Mudlet APIs are checked against the Mudlet wiki or source and listed in the family's `docs/mudlet.md`, with what could not be verified.

## Game output: recorder first
- `fixtures/` holds real captured game output, one command per file. Never edit it.
- Before writing a parser for a new command, capture its real output (the family's recorder, or a copy from the Mudlet console) and add it to `fixtures/`. Don't guess at a format: ask the user for a capture.
- `docs/formats.md` is the source of truth for each format: examples, fields, and what is still unknown. Update it with the parser.

## Git
- One branch per session (for example `session-4-polish`), started from an up-to-date `main`. Commit there.
- Ask the user before pushing or merging.
- Never commit `build/` output.

## Versions and releases (aard-scripts; full policy: `aard-scripts/docs/releasing.md`)
- A session that changes shipped behavior bumps `VERSION` in `aard-scripts/tools/packager.lua` (pre-1.0: minor for a new feature/module/migration step, patch for fixes) and adds its `aard-scripts/CHANGELOG.md` entry in the same commit. Docs, tests or tooling only: no bump (list it under `## [Unreleased]` if worth noting).
- Code sessions never create tags or releases and never push tags. Releases are decided by the maintainer's chat advisor and run by the user (`aard-scripts/tools/release.lua` pre-flight, then tag and push), only when all tests pass and the user has run and confirmed the Mudlet checklist. Tags: `v<version>-beta.N` (or `-alpha.N`/`-rc.N`) for pre-releases, `v<version>` for stable.
- Planned: no release for 0.2.x; first beta `v0.3.0-beta.1` after Session C; 1.0.0 after a multi-week beta without blocking bugs and real captures of the unverified invmon events (drop/sell, consume, vault, keyring).
- Only aard-scripts is released. aard-baseui is not part of releases.
- The repository is public: nothing private (profile paths, account names or passwords, personal notes) goes into the repo or a package; fixtures hold game output only.
