# aard-scripts

One Mudlet package for Aardwolf that holds the features of aard-inveq and aard-invclean on top of a single shared inventory model: one scan, kept current by the game's `invmon` events, checked by `verify`.

- **0.1.x (Session A):** the read-only core: model, invmon events, scan, verify. Run once in Mudlet (`fixtures/mudlet_01`).
- **0.2.0-0.2.2 (Session B):** aard-inveq 0.5.1's `eqcheck` runs here, on the model, with caching. Same report text for the same data. Checked in Mudlet through the cached eqcheck, a gear change and eqcheck deep; 0.2.1 hides the `wearable` header that 0.2.0 left on a prompt line, 0.2.2 fixes the order of eqcheck deep's lines when everything is cached. Rest of the checklist: `docs/mudlet.md`.

- **0.3.0 (Session C):** aard-invclean 0.5.0's `invclean` runs here, on the model: the same plan, categories, rules, marks, clean/dispose loop and text, with zero reads when the model is trusted, the gear check from the built-in eqcheck, and ONE fresh read of each item right before every sell, keep or drop. **Not yet run in Mudlet** (checklist: `docs/mudlet.md`).

The old packages keep working until they are retired (Session D, see `CLAUDE.md`, "Roadmap").

## Moving from aard-inveq to the built-in eqcheck

While aard-inveq is installed, aard-scripts leaves `eqcheck` to it and prints one line at load:

```
[aard] aard-inveq is installed: uninstall it to use the built-in eqcheck; the old eqcheck keeps working
```

To switch: Package Manager → uninstall `aard-inveq`, then **restart Mudlet** (so no old trigger or alias is left), and the built-in one takes over. While the old aard-invclean 0.5.x is still installed, aard-scripts publishes aard-inveq's API in the `inveq` global (`lua inveq.api.version` prints `1`) so it keeps asking which gear is an upgrade; without it (0.3.0) there is no such global. Your aard-inveq settings are imported once (below); `aard-inveq-data/` is never changed.

## Moving from aard-invclean to the built-in invclean

While aard-invclean is installed, aard-scripts leaves `invclean` to it, keeps invmon off (the old executor stops on tag lines) and publishes the `inveq` shim so the old invclean still learns which gear is an upgrade. One line at load:

```
[aard] aard-invclean is installed: uninstall it to use the built-in invclean; the old one keeps working
```

To switch: Package Manager → uninstall `aard-invclean`, then **restart Mudlet**. The built-in `invclean` takes over with the same commands. Once, your old data is imported from `<profile>/aard-invclean-data/` into `aard-scripts-data/`: the settings your new `config.lua` does not set, `rules.lua`, `marks.lua` (marks and shop refusals), `cache.lua` (invdetails), with one line saying what came over. A file that does not load gives one warning and is skipped; a file of the same name already in `aard-scripts-data/` is kept. The old folder is never changed (delete `aard-scripts-data/invclean-import.lua` to import again).

## invclean

Everything aard-invclean 0.5.0 did, with the same text (its README has the workflow, the plan example, the categories and what may be done to what): `invclean plan [all]`, `clean` (sells only), `dispose`, `mark <id>`, `unmark <id>`, `marks [clear [confirm]]`, `keep <id>`, `confirm`, `cancel`, `deep`, `cache [clear]`, `rules`, `stop`, `log`, `debug on|off`, `help`, and `invclean` alone (the report). Links and lists work as before; lists expire after 60 s.

What is different:

- **No inventory scan of its own.** Carried items, keys and bag contents come from the model. With invmon events on (the default) a plan sends nothing at all when the gear analysis and the invdetails cache are current. Without events only what is older than `eqFreshSec` (10 s) is read again (invdata, keyring data, each bag). A model never scanned, or uncertain, gets one full scan.
- **The gear check is the built-in eqcheck**, asked directly: GEAR-CANDIDATE is exactly what `eqcheck` lists, from the same cache (a cached analysis costs no command), within `inveqTimeoutSec`.
- **A fresh read right before every action.** Before each `sell`, `keep` and `drop` (+ its `sacrifice`): one `invdata` (or `invdata <bag>` if the model has the item in a bag), and the item must still be carried with the same name, flags and category as when you saw it. If the model had heard of the change (an invmon event), the item is skipped and listed ("re-planned, nothing sent"); if not, the run stops as an anomaly and the change goes to `drift.log`.
- **Replies are matched by item name.** `{invmon}`/`{invitem}` lines and a kill's lines (death, experience, loot, the corpse's autosacrifice) during a run are skipped and logged (`IGNORED`); any other unexpected line still stops the run. invmon events confirm each result; a missing one goes to `drift.log`, never stops.

`verifyEvery` (default 1) trades safety for speed: with N > 1 the read is done before the first action, before every Nth, and at once after anything unexpected (a missing confirmation, loot, a change the model did not expect); the actions in between are checked against the model only. In the tests' simulation (0.1 s per reply) a read costs about 0.1 s per action; **real timing is unmeasured**. Keep 1 unless runs feel slow: with N > 1 a change made while invmon missed it is caught only at the next read, after an action may already have been sent.

Files in `<profile>/aard-scripts-data/`: `rules.lua`, `marks.lua`, `cache.lua`, `actions.log`, `unknown-replies.txt` (as aard-invclean's), `unverified-events.log` (samples of unverified invmon events to paste back, `docs/mudlet.md`).

## Commands

| Command | |
|---|---|
| `eqcheck` | upgrades (slot, worn item and score → carried item, its level and score, `+gain`, object id), empty-slot candidates (from the compare table of an occupied slot with the same wear flag) and the slots nothing covers. Served from the cache with zero commands while your gear is unchanged (see below), with one dim line `(using data from N s ago; eqcheck fresh to rescan)` |
| `eqcheck deep` | the same, then `invdetails <id>` for carried items of a wearable type, to cover slots no compare table does. Details are cached per object id until the package reloads |
| `eqcheck fresh` | ignore every cache (the `wearable` table too) and rescan |
| `aard help` / `inveq help` | the command lists |
| `aard status` | model age, counts, invmon state, events applied, drifts, dirty items, uncertain flag, generation numbers |
| `aard scan` | full scan: `invdata`, `eqdata`, `keyring data`, then `invdata <id>` for each bag |
| `aard verify` | one `invdata`, compared with the model and applied; drift goes to `drift.log` |
| `aard invmon on\|off\|status` | the inventory update tags (turned on at the first prompt unless the old aard-invclean is installed) |
| `aard events` | the last 20 inventory events |
| `aard level` / `inveq level` | the character level `eqcheck deep` filters by, and its source (GMCP, else `characterLevel`) |
| `aard record <cmd>` / `inveq record <cmd>` | send a **read-only** command (`invdata`, `eqdata`, `keyring data`, `wearable`, `compare <slot> wearable`, `invdetails <id>`) and save its raw reply to `<profile>/aard-scripts-data/recordings/<timestamp>_<slug>.txt`. For anything else, type it yourself and copy the console |
| `inveq scan [refresh]` | the compare sweep, one line per slot (`refresh`: re-read `wearable`) |
| `aard stop` / `inveq stop` | abort a scan, verify, toggle, eqcheck, deep lookup or recording (`invclean stop`: invclean's reads and actions) |
| `invclean ...` | see "invclean" above (`invclean help`) |
| `aard debug on\|off` / `inveq debug on\|off` | keep raw tags, blocks and prompts on screen; echo debug lines |

The raw `{invmon}`, `{invitem}`, data blocks, compare tables and the bare prompts between our own reads are hidden; a line with any other text is never hidden.

### How eqcheck reads the game now

1. **The model.** Carried and worn items come from the model. With invmon events on, it is current and nothing is read. When it cannot be trusted (invmon off — it stays off while the old aard-invclean is installed —, the model is uncertain, or carried/worn items are dirty), eqcheck first does a **cheap refresh**: one `invdata` and one `eqdata`. Within `eqFreshSec` (10 s) of such a read nothing is read again. A model never scanned gets a full scan first.
2. **The cache.** The finished analysis is kept, keyed by the gear generation (it changes when you wear or remove something, gain or lose wearable gear, or level), your level and the settings that change results. While that key holds and the analysis is younger than `eqAnalysisMaxAgeSec` (600 s), eqcheck sends nothing. Potions, keys, gold and other non-gear changes do not invalidate it.
3. **The compare sweep.** Otherwise `compare <slot> wearable` for each occupied slot (the server applies the wearability rules), after `wearable` the first time in a session.

### [wear] links (`links = true`)

Each upgrade gets a `[wear]` link, as in aard-inveq. A click re-reads your inventory (`invdata`), then checks that the item is still carried, still a candidate in the **current** analysis and that your level has not changed; only then does it send `wear <id>` (with the slot for paired slots, e.g. `wear <id> neck2`). Otherwise one line says why and nothing is sent. This is the only command aard-scripts sends that changes anything: it is reversible (`remove`), and only a click sends it.

### Level-up reminder

When your level goes up (GMCP), `[inveq] you reached level N, type eqcheck to look for upgrades`. Not on login, after a reconnect, or when the level first becomes known. `levelHint = false` turns it off.

## Settings

`<profile>/aard-scripts-data/config.lua`, e.g. `return { minDiff = 5, links = true }`. A bad value keeps the default and prints one warning line. Settings, ranges and defaults: `src/aard/config.lua`.

| Setting | Default | |
|---|---|---|
| `eqFreshSec` | 10 | seconds after an `invdata` + `eqdata` read during which eqcheck trusts the model without events |
| `eqAnalysisMaxAgeSec` | 600 | the longest a cached analysis is served |
| `minDiff`, `maxPerSlot`, `maxEmpty` | 1, 3, 3 | an upgrade must win by `minDiff`; lines per slot / per empty-slot group |
| `ignore`, `ignoreSlots` | `{ "sleeping" }` | slots never compared / empty slots never reported |
| `ignoreEmptySlots` | `{}` | empty slots never suggested or listed, e.g. `{ "second" }` |
| `secondNeedsNoShield` | false | guardians: a shield does not block the empty `second` slot (a held item still does) |
| `deepTypes` | `{ 1, 3, 4, 5, 6, 7 }` | invdata types `eqcheck deep` looks up |
| `characterLevel` | none | the level when GMCP gives none |
| `links`, `levelHint` | false, true | [wear] links; the level-up reminder |
| `recordIdle`, `recordMax` | 2, 20 | recorder idle / total seconds |
| `verifyEvery` | 1 | invclean: a fresh read before every Nth action (see "invclean") |
| `actionDelayMs` | 300 | invclean: milliseconds between two actions (the sacrifice after its drop is never delayed) |
| `cleanGear`, `cleanReview`, `cleanSkipCandidates` | true, true, true | what `invclean clean` offers (aard-invclean's meaning) |
| `gearLevelMargin`, `inveqTimeoutSec` | 0, 30 | clean leaves out gear up to N levels above you; how long to wait for the gear check |
| `keyWarnDays`, `deepDelayMs`, `deepMax` | 3, 150, 80 | the report's key warning; invdetails pacing and count per run |
| core settings | | `timeout`, `sendDelay`, `promptPattern`, `autoInvmon`, `modelMaxAgeSec`, ... (see `src/aard/config.lua`). `invmonWithInvclean` is obsolete since 0.3.0 (read, ignored) |

**Import from aard-inveq (once).** If `<profile>/aard-inveq-data/config.lua` exists, every aard-inveq setting it defines that your new config does not set is adopted, and one line names them. The adopted values are kept in `aard-scripts-data/inveq-import.lua` (your `config.lua` overrides them; delete the file to import again). The old file is never written.

The dual-wield rule, as in aard-inveq: while a shield is worn or anything is held, eqcheck suggests nothing for an empty `second` slot and prints `second: skipped (...)`; not checked: the off-hand weapon's weight and the dual wield skill.

## Install

Download the `.mpackage` from the repository's Releases page (see the [root README](../README.md#install-aard-scripts)), or build it yourself (below). Changes per version: [`CHANGELOG.md`](CHANGELOG.md).

## Build and test

```bash
luajit aard-scripts/tools/build.lua
```

writes `build/aard-scripts.mpackage`. With `--version 0.3.0-beta.1` (what the release workflow does) it writes `build/aard-scripts-0.3.0-beta.1.mpackage` with that version inside; the plain part must equal `VERSION` in `tools/packager.lua`. Releases: [`docs/releasing.md`](docs/releasing.md).

```bash
luajit aard-scripts/tests/run.lua
```

Docs: [`docs/formats.md`](docs/formats.md) (what the game prints), [`docs/api.md`](docs/api.md) (the internal API and the `inveq` shim), [`docs/mudlet.md`](docs/mudlet.md) (Mudlet APIs, install, manual checklist), [`docs/releasing.md`](docs/releasing.md) (versions and releases).
