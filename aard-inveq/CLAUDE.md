# aard-inveq: notes for future sessions

## Goal
A Mudlet package for Aardwolf that compares carried equipment with worn equipment and highlights upgrades, including items that fit an empty slot. Done: the parsing layer, the capture/scan layer, the Mudlet glue, the recorder, the package build (Sessions 1-2) and the analysis and report behind `eqcheck` / `eqcheck deep` (Session 3: `analyze.lua`, `deep.lua`, `report.build`), and polish in Session 4 (`screen.lua`: clean console during scans; item levels and merged duplicates in the report; `levelwatch.lua`: level-up reminder). 0.5.0: the public read-only API `inveq.api` (`api.lua`, `docs/api.md`, version 1) for aard-invclean. 0.5.1: the empty `second` slot is skipped while a shield is worn or an item is held (dual wield removes them), settings `ignoreEmptySlots` and `secondNeedsNoShield`, API field `skipped`. Not done: bags (`includeBags`) waits for a capture of `compare <slot> wearable containers` (`fixtures/compare_body_containers.txt`). Next: whatever the manual Mudlet checklist turns up.

## Boundaries
- Repository-wide conventions are in `../CLAUDE.md` (layout, prefixes, recorder first, git). Work only inside `aard-inveq/`. Don't touch sibling folders in `Aardwolf-scripts/`, and don't add files at the repo root without asking.
- `fixtures/` holds real captures. Don't edit them. To cover a case they lack, put a synthetic line in the test itself.
- Don't guess at unknown game formats (listed in `docs/formats.md`). Ask the user for a capture.

## Conventions
- Lua 5.1 (what Mudlet embeds; see https://wiki.mudlet.org/w/Manual:Introduction). No `goto`, `//`, bitwise operators, `table.unpack` or the `utf8` library.
- `src/inveq/*.lua` are pure modules (`local M = {} ... return M`). Load them with `require("inveq.<name>")` and `src/` on `package.path`. Keep Mudlet APIs out of them.
- Parsers take a string or an array of lines, and return plain tables.
- Mudlet code goes only in `mudlet/main.lua`, and only wiring: no parsing or decisions there. Anything it creates is recorded in the `inveq` global and removed by `inveq.teardown()`.
- Everything Mudlet-visible uses the prefix `inveq` (the global, alias, trigger code). The one exception is the `eqcheck` alias, which the user asked for by name. The package name is `aard-inveq`. No dependencies on other packages in this repo.
- Never send a command that changes the character (wear, remove, drop) on the user's behalf. Links that send `wear` only act on a click and are off by default.
- `inveq.deep` runs as a job on the scanner (`startJob`/`request`/`finishJob` in `scan.lua`), so a scan and deep lookups share one capture machine, the pacing and `inveq stop`.
- User settings: `<profile>/aard-inveq-data/config.lua`, loaded once at startup through `config.readOverrideFile` + `config.apply`. New settings need an entry in `config.TYPES`.
- Build with `luajit aard-inveq/tools/build.lua`; `build/` is not committed. `docs/mudlet.md` lists the Mudlet APIs used and what is unverified.
- Object ids are Lua numbers. They are the only reliable key: names get cut off and colored.
- `inveq.api` (docs/api.md) is a contract with other packages: don't change the result shape or the rules without raising `api.version`. It never prints, sends only what `eqcheck` sends, refuses with `"busy"` while anything runs, and calls back exactly once. Other packages reach it only through the `inveq` global and `pcall`; inveq never calls into another package.

## Game rules the analysis applies
- Dual wield (0.5.1, `analyze.offhandBlocked`): an empty off-hand slot (every `wield`-flag slot after the first, i.e. `second`) gets no suggestions while a `shield`-flag or `hold`-flag slot is occupied; it is listed as skipped ("shield" / "held"). Sources: `help dual wield` ("there is no room to use a shield or hold other objects while using two weapons", "Using dual will automatically remove held/shield items") and `help shields` ("Unless you are a guardian, you may not wield a secondary weapon while wearing a shield"). Known limitation: Paladin Guardians are not detected; `secondNeedsNoShield = true` turns the shield part off for them. Not enforced (documented only): the off-hand weapon's weight (half of the main weapon or less) and whether the dual wield skill is learned.
- The recorded character in `fixtures/eqdata.txt` wears a shield and holds a potion, so on the real fixtures `second` is skipped. Tests that need `second` candidates use `scanfixture.build{ offhandFree = true }` (the same eqdata without those two rows).

## Tests
`luajit aard-inveq/tests/run.lua` (LuaJIT is installed through Homebrew). The runner is plain Lua with no busted. To add a test file, create `tests/test_<name>.lua` and list it in `tests/run.lua`. `tests/scanfixture.lua` builds a full scan result from the fixtures; `tests/fakemudlet.lua` runs the built package script (aliases, timers, `echoLink` clicks, a `gmcp` table).
