# aard-scripts: notes for future sessions

## Goal and decision
The user wants ONE package, aard-scripts, with a shared core plus the features of aard-inveq and aard-invclean, so a single inventory model (one scan, kept current by the game's invmon events) serves everything. aard-baseui stays a separate package. The migration is staged; the existing packages keep working untouched until their features have moved.

## Roadmap
- **Session A (0.1.0-0.1.1, done):** 0.1.0 run once in Mudlet (fixtures/mudlet_01): install next to the old packages, scan, invmon on/off, remove/wear events, verify without drift; 0.1.1 hides the prompt that carries our block tag during a read. Still open: docs/mudlet.md checklist. core + inventory model + invmon event handling + seeding scan + verify/drift check. No user-facing features beyond help/status/scan/verify/invmon/events/stop/debug.
- **Session B (0.2.0-0.2.2, done):** run in Mudlet: checklist steps 1-5 passed (report identical to aard-inveq's in fixtures/mudlet_01 for the same character; cached second eqcheck sent only invdata + eqdata with invmon off; remove/wear shield rescanned; eqcheck deep found the shield for the empty slot). 0.2.1 hides wearable's header left on the prompt's line; 0.2.2 prints "looking up" before the report when every invdetails is cached. Steps 6-10 open. aard-inveq 0.5.1's features run on the model (`src/aard/eq*.lua`, see "eqcheck" below): eqcheck / deep / fresh, report, [wear] links, level-up reminder, recorder (read-only), the `inveq` API shim. aard-inveq's 155 tests ported (`tests/test_eq_*.lua`; setup changes marked in each file).
- **Session C:** move aard-invclean onto the model (plan from the model; ONE verify read before every mutating action); migrate marks/cache/rules/config from `aard-invclean-data/` (aard-inveq's settings are already imported, `aard-scripts-data/inveq-import.lua`). Retire the `inveq` compatibility shim once invclean's features ask `aard.eq` directly (remove `src/aard/eq_api.lua`'s publication in `mudlet/main.lua`, the `inveq` global and alias, `tests/test_eq_shim.lua`'s contract part).
- **Session D:** retire the old packages (and with them the coexistence check, `aard.eqOff`), a build-all tool, docs. If the shim is still there, remove it here at the latest.

## The rule for every future feature
**Caches serve display and planning; every mutating action must verify first.** Call `verify` (docs/api.md) immediately before acting and revalidate each target against its result. The first (and in 0.2.0 the only) mutating command is the [wear] link (below).

## For Session C (from the user)
- An autosacrifice reply `<god> gives you N gold coins for <corpse>.` (fixtures/invmon_02_loot_pickup.txt) has the same shape as a rewarded sacrifice. The reply parser used by mutating actions must match the item NAME being sacrificed.
- With invmon on, a `keep` reply carries an `{invitem}` line and sells/drops presumably an `{invmon}3`: the executor must ignore tag lines (aard-invclean 0.5.0's executor stops on them, which is why `autoInvmon` stays off while the `invclean` global exists).
- `keep`/`unkeep` emit `{invitem}` rows with the new flags; container moves never change K.

## eqcheck (Session B)
- `aard.eq` (controller) on `aard.engine`; ported modules `eq_wearable`, `eq_itemdata`, `eq_compare`, `eq_invdetails`, `eq_slots`, `eq_capture`, `eq_analyze`, `eq_deep`, `eq_report`, `eq_levelwatch`, `eq_recorder` are aard-inveq's, unchanged except requires and command text (built in `aard.sender`); `eq_scan` is the compare sweep (no eqdata/invdata: those come from the model); `eq_api` the shim; `eq_defaults` = `aard.config.defaults()`. Output must stay identical to aard-inveq for the same data (`tests/test_eq_report.lua` snapshots, `test_eq_cache.lua` "same text").
- Engine hooks added for it: `addFeeder` (extra line consumers, their `isBusy` hides bare prompts), `claim`/`release` (the job slot for the sweep and deep), `readScopes` (the cheap refresh; it ends its job before calling back).
- Model trust (`Q:modelNeeds`): never seeded → `ensure` (full scan); uncertain or dirty carried/worn → cheap refresh (`invdata` + `eqdata`); else trusted if invmon is on or both were read within `eqFreshSec`; otherwise cheap refresh.
- Cache keys: analysis `g<gearGeneration>|L<level>|<settings>` where settings = `minDiff, maxPerSlot, maxEmpty, ignoreSlots, ignoreEmptySlots, secondNeedsNoShield, ignore, characterLevel` (`M.RESULT_KEYS`), level = GMCP level else `characterLevel`; served while equal and younger than `eqAnalysisMaxAgeSec`; only stored when the sweep had no errors and gear did not change during it. Compare per slot: `<slot>|<analysis key>`, same age limit, failures never cached. `wearable`: per session, keyed by the settings; cleared by `eqcheck fresh`, a settings change, `sysConnectionEvent`. A gear change (model `onChange` with `info.gear`) drops analysis and compare caches at once. `eqcheck deep` reuses the analysis; its invdetails cache is aard-inveq's (per object id, pruned to carried ids).
- **The `inveq` shim** (`eq_api`, published as `inveq = { _package = "aard-scripts", api }`): aard-inveq's docs/api.md version 1, fed by the new pipeline; without `maxAge` it runs the normal eqcheck pipeline (which may serve its cache); `maxAge` returns the last analysis (age = its data's age). No `teardown` field on purpose (aard-inveq's script calls `inveq.teardown()` of whatever it finds). TO BE REMOVED in Session C/D (Roadmap).
- **Coexistence:** a global `inveq` without our `_package` means aard-inveq is installed: the eq module does not load (or switches itself off at the next use if aard-inveq loaded after us: `eqActive`), one line, nothing else changes; our teardown never touches a foreign `inveq`.
- Output prefix `[inveq]` for eq lines (as aard-inveq printed them); `[aard]` for the core.

## Names (prefix `aard`)
- Global `aard` (with `aard._package = "aard-scripts"`), alias `aard ...`, event handler user `aard`, modules `aard.<name>`, data folder `<profile>/aard-scripts-data/` (the folder name uses the package name, as the user asked). Checked against the other families: inveq, invclean, BaseUI/aardMapTriggers. A foreign global `aard` is never overwritten: the package prints one line and does nothing.
- Package name `aard-scripts`; version `VERSION` in `tools/packager.lua` only (0.2.2), always plain X.Y.Z. A release build stamps the tag's full version (`build.lua --version 0.3.0-beta.1`, or `AARD_BUILD_VERSION`): file `aard-scripts-<version>.mpackage`, `version` in config.lua and the script; `mpackage` stays `aard-scripts`.
- Exceptions (asked for by the user, Session B): the aliases `eqcheck` and `inveq`, and the global `inveq` (the compatibility shim), all from aard-inveq; created only while aard-inveq is not installed, so the two never coexist. Recordings and the import store live in `aard-scripts-data/`.

## Boundaries
- Repository-wide conventions: `../CLAUDE.md`. Work only inside `aard-scripts/` (until Session D).
- Self-contained: code from aard-invclean/aard-inveq (colors, itemdata, capture, scan, screen, config, glue, build tool, fakemudlet, testlib, and in Session B aard-inveq's modules and tests) is COPIED. Never `require` across packages. Runtime looks at other packages: `type(invclean) == "table"` decides whether invmon is turned on automatically; a foreign `inveq` global switches the eq module off; `<profile>/aard-inveq-data/config.lua` is READ once for the import, never written.
- `fixtures/`: real captures, never edited. `fixtures/from-invclean/`, `fixtures/from-inveq/` are copies (provenance in fixtures/README.md). Synthetic lines go in the tests, marked as such.
- Unknown formats (docs/formats.md, "Still unconfirmed"): ask the user for a capture.

## Versions and releases (policy: `docs/releasing.md`, root `../CLAUDE.md`)
- Changing shipped behavior: bump `VERSION` in `tools/packager.lua` (pre-1.0: minor = new feature/module/migration step, patch = fix) and update `tests/test_build.lua`'s version check, and add the `CHANGELOG.md` section, all in the same commit. Docs/tests/tooling only: no bump.
- Never tag, release or push a tag. The user does it after `luajit aard-scripts/tools/release.lua v<version>[-beta.N]` (pre-flight only); `.github/workflows/release.yml` builds and publishes.
- Planned: no release for 0.2.x; `v0.3.0-beta.1` after Session C; 1.0.0 after a multi-week beta and real captures of the unverified invmon events (drop/sell, consume, vault, keyring).
- The package ships only `config.lua` and `aard-scripts.xml` (the script: `mudlet/main.lua` + `src/aard/*.lua`). Never put profile paths, account details or personal notes in code, docs or fixtures: the repository is public.

## Exceptions agreed with the user
- Git: work directly on `main` (no branch per session), commit as you go, push `main` when the session is done and tests pass.

## Architecture
- `src/aard/` (pure Lua 5.1, no Mudlet APIs): `prompt` (bonus-indicator prefixes), `util`, `colors`, `config` (SPECS with type/range; bad value → default + one warning), `log` (ring buffer), `sender` (the allowlist), `itemdata` (row/block parser), `capture` (tag capture engine), `scan` (read jobs: `seed`, `read(steps)`), `model` (items, views, generations, diff, applyScope, replace), `invmon` (tag parser + event processor), `toggle` (invmon handshake), `driftlog`, `screen` (hide/strip decisions), `engine` (ties it all; injected send/timer/clock/say), `api`, `text` (help/status/events/report lines).
- `mudlet/main.lua`: wiring only. `gateSend` is the ONE `send()`. Everything created is recorded in `aard` and removed by `aard.teardown(uninstalling)`; uninstalling also sends `invmon` once if the package had turned it on.
- Model locations: worn (wearloc ≠ -1), keyring, bag (containerId), carried. Moves never touch flags or `dirty`.
- Events during a read job are applied live, recorded, and replayed after the job's data is applied (idempotent); differences on ids they touched are `expected`, not drift.
- `autoRefresh`: dirty items are re-read where they are (invdata / eqdata / keyring data / invdata <bag>) after `refreshDelaySec`. Uncertainty (unknown action, malformed tag, disconnect, invmon turned back on) waits for the next `verify`/`ensure`, which rescan fully.
- No-events mode (the toggle never answered): the model works but is stale after `modelMaxAgeSec`; one warning.
- Object ids exceed 2^31: format with `%.0f` (`util.idString`).

## Safety
Read-only forms (`aard.sender.ALLOWED`): `invdata`, `invdata <digits>`, `eqdata`, `keyring data`, `invmon` (Session A), `wearable`, `compare <slot> wearable`, `invdetails <digits>` (Session B: exactly what aard-inveq sent). The core scanner refuses `invmon`; the eq scanner sends only wearable/compare/invdetails; the toggle sends only the literal `invmon`; `aard record` only allowlisted reads (not invmon).

**The one mutating form (Session B, agreed with the user): the [wear] link,** `wear <digits>` / `wear <digits> <slot>` (`aard.sender.WEAR`, built only by `sender.wearCommand`). The gate passes it only with purpose `"wear"`, which only `aard.eq.wearClick` gives, after `engine:verify` and `wearRefusal` (id still carried, still a candidate in the current analysis with the same gearGeneration, level unchanged). It is reversible and sent only on a click; refusals print one line and send nothing (`tests/test_eq_wear.lua`).

`tests/test_safety.lua` replays every command (eqcheck ones included) and fixture with hostile reply text and fails on anything else; it also counts the `send(` paths (glue: 1, scan: 1, toggle: 1, eq_scan: 1, eq: 3 = sweep transport, record, wear) and rejects command-building string literals outside `sender.lua`. Extending the allowlist needs the user's go-ahead and new safety tests.

## Tests
`luajit aard-scripts/tests/run.lua` (plain Lua). `tests/world.lua`: a virtual-time fake game around the engine; `tests/seed.lua`: a world seeded from container_01 (one synthetic change, documented there); `tests/fakemudlet.lua`: runs the built package script. eqcheck: `tests/eqworld.lua` (aard-inveq's recorded character as replies), `tests/eqglue.lua` (the package on it; invmon on by default), `eqmock`/`eqscanfixture` (aard-inveq's helpers). `T.fixture(name)` also looks in `fixtures/from-inveq/`. Add `tests/test_<name>.lua` and list it in `tests/run.lua`. The old packages' suites must stay green untouched.
