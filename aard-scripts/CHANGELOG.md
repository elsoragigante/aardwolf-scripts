# Changelog

All notable changes to aard-scripts. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [Semantic Versioning](https://semver.org/) (before 1.0: minor for a new feature, module or migration step, patch for fixes). The version lives in `tools/packager.lua`; how releases are made: [`docs/releasing.md`](docs/releasing.md).

None of the versions below was published as a release: they were built from the repository and run in Mudlet by the maintainer only.

## [Unreleased]

## [0.2.2] - 2026-12-08

### Fixed
- `eqcheck deep` printed `eqcheck deep: looking up N carried items` after the report when every `invdetails` was already cached; it now comes before the report (seen in Mudlet with 0.2.1; aard-inveq had the same order).

## [0.2.1] - 2026-12-08

### Fixed
- After the first `eqcheck` of a session, the header of the `wearable` reply (`Num Keyword ... Wear Flag`) stayed on screen at the end of a prompt line. The header of our own replies (`wearable`, `Comparing worn`) on the prompt's line is now hidden during our reads (seen in Mudlet with 0.2.0).

## [0.2.0] - 2026-12-08

Session B: aard-inveq 0.5.1's features run on the shared inventory model.

### Added
- `eqcheck`: upgrades for worn slots and candidates for empty slots, with the same report text as aard-inveq for the same data. Carried and worn items come from the model; when the model cannot be trusted, a cheap refresh (one `invdata` + one `eqdata`) runs first.
- `eqcheck deep`: `invdetails` lookups for carried wearable items to cover slots no compare table does; details cached per object id.
- `eqcheck fresh`: ignore every cache and rescan.
- Analysis caching keyed by the gear generation, level and the settings that change results (`eqAnalysisMaxAgeSec`, default 600 s); potions, keys and gold do not invalidate it.
- The `[wear]` link (`links = true`): a click re-reads the inventory (`invdata`), checks the item is still carried, still a candidate in the current analysis and the level is unchanged, and only then sends `wear <id>` (with the slot for paired slots). The only command aard-scripts sends that changes anything; reversible, and only on a click.
- The `inveq` compatibility shim: aard-inveq's API (version 1) published in the `inveq` global so aard-invclean 0.5.x keeps working. Steps aside while aard-inveq itself is installed. To be removed in a later version.
- One-time import of aard-inveq's settings from `aard-inveq-data/config.lua` (never written) into `aard-scripts-data/inveq-import.lua`.
- Level-up reminder, `aard level`, `aard record` / `inveq record` for the eqcheck reads, `inveq scan`.
- Read-only allowlist extended with `wearable`, `compare <slot> wearable`, `invdetails <id>` (what aard-inveq sent).

## [0.1.1] - 2026-12-08

### Fixed
- During `aard scan` / `aard verify`, the prompt that carries our block tag stayed on screen; it is now hidden (seen in the first Mudlet run, `fixtures/mudlet_01`).

## [0.1.0] - 2026-12-08

Session A: the read-only core.

### Added
- The shared inventory model: worn, keyring, bags and carried items, seeded by a full scan (`invdata`, `eqdata`, `keyring data`, `invdata <bag>`).
- `invmon` event handling keeps the model current (turned on at the first prompt unless aard-invclean is installed); events during a read are replayed after it.
- `aard verify` (one `invdata`, compared with the model and applied) with a drift log.
- `aard help`, `status`, `scan`, `verify`, `invmon on|off|status`, `events`, `stop`, `debug on|off`.
- Hiding of the raw `{invmon}` / `{invitem}` tags and data blocks of our own reads.
- A send allowlist of read-only commands (`invdata`, `invdata <id>`, `eqdata`, `keyring data`, `invmon`), enforced by one send gate and a safety test suite.

