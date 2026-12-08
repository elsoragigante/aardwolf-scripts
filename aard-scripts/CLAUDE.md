# aard-scripts: notes for future sessions

## Goal and decision
The user wants ONE package, aard-scripts, with a shared core plus the features of aard-inveq and aard-invclean, so a single inventory model (one scan, kept current by the game's invmon events) serves everything. aard-baseui stays a separate package. The migration is staged; the existing packages keep working untouched until their features have moved.

## Roadmap
- **Session A (0.1.0-0.1.1, done):** 0.1.0 run once in Mudlet (fixtures/mudlet_01): install next to the old packages, scan, invmon on/off, remove/wear events, verify without drift; 0.1.1 hides the prompt that carries our block tag during a read. Still open: docs/mudlet.md checklist. core + inventory model + invmon event handling + seeding scan + verify/drift check. No user-facing features beyond help/status/scan/verify/invmon/events/stop/debug.
- **Session B:** move aard-inveq's features onto the model (analysis cached by `gearGeneration`; the `compare` commands remain because the server applies wearability rules).
- **Session C:** move aard-invclean onto the model (plan from the model; ONE verify read before every mutating action); migrate marks/cache/rules/config from `aard-invclean-data/` and `aard-inveq-data/`.
- **Session D:** retire the old packages, a build-all tool, docs.

## The rule for every future feature
**Caches serve display and planning; every mutating action must verify first.** Call `verify` (docs/api.md) immediately before acting and revalidate each target against its result. Nothing in Session A acts.

## For Session C (from the user)
- An autosacrifice reply `<god> gives you N gold coins for <corpse>.` (fixtures/invmon_02_loot_pickup.txt) has the same shape as a rewarded sacrifice. The reply parser used by mutating actions must match the item NAME being sacrificed.
- With invmon on, a `keep` reply carries an `{invitem}` line and sells/drops presumably an `{invmon}3`: the executor must ignore tag lines (aard-invclean 0.5.0's executor stops on them, which is why `autoInvmon` stays off while the `invclean` global exists).
- `keep`/`unkeep` emit `{invitem}` rows with the new flags; container moves never change K.

## Names (prefix `aard`)
- Global `aard` (with `aard._package = "aard-scripts"`), alias `aard ...`, event handler user `aard`, modules `aard.<name>`, data folder `<profile>/aard-scripts-data/` (the folder name uses the package name, as the user asked). Checked against the other families: inveq, invclean, BaseUI/aardMapTriggers. A foreign global `aard` is never overwritten: the package prints one line and does nothing.
- Package name `aard-scripts`; version `VERSION` in `tools/packager.lua` only (0.1.0).

## Boundaries
- Repository-wide conventions: `../CLAUDE.md`. Work only inside `aard-scripts/` (until Session D).
- Self-contained: code from aard-invclean/aard-inveq (colors, itemdata, capture, scan, screen, config, glue, build tool, fakemudlet, testlib) is COPIED. Never `require` across packages. The one runtime look at another package: `type(invclean) == "table"` decides whether invmon is turned on automatically.
- `fixtures/`: real captures, never edited. `fixtures/from-invclean/`, `fixtures/from-inveq/` are copies (provenance in fixtures/README.md). Synthetic lines go in the tests, marked as such.
- Unknown formats (docs/formats.md, "Still unconfirmed"): ask the user for a capture.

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
Session A may send ONLY `invdata`, `invdata <digits>`, `eqdata`, `keyring data`, `invmon` (`aard.sender.ALLOWED`). The scanner additionally refuses `invmon`; the toggle sends only the literal `invmon`. `tests/test_safety.lua` replays every command and fixture with hostile reply text and fails on anything else; it also counts the `send(` paths (glue: 1, scan: 1, toggle: 1) and rejects command-building string literals. Extending the allowlist needs the user's go-ahead and new safety tests.

## Tests
`luajit aard-scripts/tests/run.lua` (plain Lua). `tests/world.lua`: a virtual-time fake game around the engine; `tests/seed.lua`: a world seeded from container_01 (one synthetic change, documented there); `tests/fakemudlet.lua`: runs the built package script. Add `tests/test_<name>.lua` and list it in `tests/run.lua`.
