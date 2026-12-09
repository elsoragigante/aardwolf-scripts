# Changelog

All notable changes to aard-scripts. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [Semantic Versioning](https://semver.org/) (before 1.0: minor for a new feature, module or migration step, patch for fixes). The version lives in `tools/packager.lua`; how releases are made: [`docs/releasing.md`](docs/releasing.md).

None of the versions below was published as a release: they were built from the repository and run in Mudlet by the maintainer only.

## [Unreleased]

### Added
- Fixtures from the first Mudlet use of 0.3.0: `invmon_03_unverified_drop_sell_eat_quaff.txt` (real `{invmon}3` for a drop and a sale, `{invmon}7` for food and a potion, with their order) and `invclean_01_dispose_with_invmon_actions_log.txt` (the first invclean dispose: verify read, drop, sacrifice, `1 gold coin`, confirmed by `{invmon}3`); replay tests; docs/formats.md updated. No change to shipped behavior.

## [0.3.1] - 2026-12-08

### Added
- `aard guide`: a short quick start in the game window (hunt, upgrade with `eqcheck`, `invclean plan` / `keep` / `clean` / `mark` / `dispose`, repeat, and what to type if something looks wrong). Listed in `aard help`.
- On the first load after a fresh install (no `aard-scripts-data/config.lua` yet) one line: "type aard guide for a quick start". It is printed once (a marker file, `aard-scripts-data/guide-hint-shown.txt`, keeps it from coming back).
- `docs/guide.md` is the single source of that text: `aard guide`, the top of the root README.md and the start of the release notes use it; `tests/test_guide.lua` fails if the copies drift.

### Changed
- The release notes are written by `tools/notes.lua` (guide, then the CHANGELOG section, then the install paragraph); `tools/release.lua` checks them and writes a preview to `build/release-notes.md`. The install paragraph now names invclean's actions next to `wear`.

## [0.3.0] - 2026-12-08

Session C: aard-invclean 0.5.0's features run on the shared inventory model. Not yet run in Mudlet.

### Added
- `invclean` (plan [all], clean, dispose, mark, unmark, marks [clear confirm], keep <id>, deep, cache [clear], rules, stop, log, debug, help, and the report): the same categories, rules file, marks, confirmation screens, stop-on-anomaly, actions.log and unknown-replies.txt, and the same text as aard-invclean 0.5.0 for the same data.
- Carried items, keys and bag contents come from the model: a second `invclean plan` with invmon events on sends no command; without events only what is older than `eqFreshSec` is read again.
- GEAR-CANDIDATE comes from the built-in eqcheck in process (same analysis cache as `eqcheck`), not through the `inveq` global.
- A verify read before every mutating action (`sell`, `keep`, `drop` + its `sacrifice`): one `invdata` (or `invdata <bag>`), applied to the model, and the item re-checked (still carried, same name, flags and category). A change the model expected skips the item; one it did not expect stops the run and is written to drift.log. New setting `verifyEvery` (default 1).
- invmon events confirm each result (`{invmon}3` for a sale or drop, `{invitem}` with K for a keep); a missing or wrong one goes to drift.log and actions.log, never stops.
- `<profile>/aard-scripts-data/unverified-events.log`: the first 5 samples per session of each invmon action without a real capture (3, 7, 9, 10, 11, 12), with two lines before and after.
- One-time import of `<profile>/aard-invclean-data/` (config.lua keys, rules.lua, marks.lua, cache.lua) into `aard-scripts-data/`, one line; the old files are never changed.
- The send allowlist now includes invclean's four by-id actions (`sell|keep|drop|sacrifice <id>`), passed by the gate only from the action executor. `destroy` is never sent.

### Changed
- invmon is turned on at the first prompt unless the OLD aard-invclean is installed (then it stays off and nothing else is printed). `invmonWithInvclean` is obsolete: still read without a warning, ignored.
- Replies to actions are matched by item name: `{invmon}`/`{invitem}` lines and a kill's lines (death, experience, loot, the corpse's autosacrifice) during an action are skipped, never an anomaly. Any other unknown line still stops the run.
- The `inveq` compatibility shim is published only while the old aard-invclean is installed (its only client). To be removed in Session D.
- The bare prompt that closes the [wear] link's re-read (and invclean's verify reads) is hidden; `invclean plan` leaves no bare prompts or raw tags (aard-invclean left four).
- While the old aard-invclean is installed the built-in invclean does not load (one line); in either load order.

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

