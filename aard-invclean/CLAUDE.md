# aard-invclean: notes for future sessions

## Goal
A Mudlet package for Aardwolf that helps clean up the inventory: what to keep, sell or dispose of.
- Done (Session 1, 0.1.0): parsers for every captured format, a read-only scan (`invdata`, `keyring data`, `invdata <id>` per container) and the `invclean` report.
- Done (Session 2, 0.2.0): `invclean deep` (`invdetails <id>` for unkept items that need it, cached), the rules file, `classify()`, and `invclean plan`, a dry run. Still no mutating command.
- Not run in Mudlet yet (either version): the manual checklist in `docs/mudlet.md` is the next step.

## Boundaries
- Repository-wide conventions are in `../CLAUDE.md` (layout, prefixes, recorder first). Work only inside `aard-invclean/`.
- Self-contained: code reused from aard-inveq (colors, util, config helpers, capture, scan, screen, glue, build tool, fakemudlet) is COPIED here. Never `require` across packages.
- `fixtures/` holds real captures. Don't edit them. To cover a case they lack, put a synthetic line in the test itself. Unknown formats (listed in `docs/formats.md` under Unconfirmed): ask the user for a capture.

## Exceptions agreed with the user
- Git for this family: work directly on `main` (no branch per session), commit as you go, push `main` when the session is done and tests pass, without asking first.

## Conventions
- Prefix `invclean` for everything Mudlet-visible: the global, the alias, the event handler user, the data folder `<profile>/aard-invclean-data/`. Package name `aard-invclean`.
- Lua 5.1. Pure modules in `src/invclean/` (`require("invclean.<name>")`), no Mudlet APIs. Parsers accept a string or an array of lines, never throw, and return nil/empty plus notes on bad input.
- `mudlet/main.lua` is wiring only. Everything it creates is recorded in `invclean` and removed by `invclean.teardown()` (re-run or `sysUninstallPackage`).
- Output from triggers and timers goes through `sayLater` (a `tempTimer(0)`): text echoed onto a line that is then deleted is lost.
- Object ids are Lua numbers and exceed 2^31: format them with `%.0f`, never `%d`.
- Version: `VERSION` in `tools/packager.lua` only. Settings: `config.lua` defaults; new settings need an entry in `config.TYPES`.
- Tests: `luajit aard-invclean/tests/run.lua`; add `tests/test_<name>.lua` and list it in `tests/run.lua`. `tests/fakemudlet.lua` runs the built script; `tests/mock.lua` is a virtual-time transport for the scanner; `tests/fixturedata.lua` gives rows and parsed invdetails from the fixtures.
- Data files in `<profile>/aard-invclean-data/`: `config.lua` (settings, read at load), `rules.lua` (read per plan), `cache.lua` (invdetails cache, written by the package).

## Safety (read before adding any command)
- Every command leaves through `Scanner:sendSafe`, which allows only `invclean.scan.ALLOWED`. Session 2 allows exactly `invdata`, `invdata <id>`, `keyring data`, `invdetails <id>`. `tests/test_safety.lua` fails on anything else and counts the `send(` calls in the source. A later session that adds commands must widen the allowlist deliberately and update that test.
- `sell all` sells EVERYTHING unkept, including valuable unflagged items such as the user's bag (value 2000). Any future sell action must send explicit per-item or per-keyword commands, never a bare `sell all`, and must refuse to act on kept items.
- Items inside bags are not known to be protected from `sell all` / `drop all`. Do not assume they are.
- Sacrifice removed a worthless item even when the reply was "not impressed". A rewarded-sacrifice message has not been captured.
- `sell all` prints nothing for items it skips: verify any action by re-reading the inventory.
- Type 10 "Trash" includes things the user wants (permits, passes, ID cards). Never treat a type as disposable by itself.
- **Shop keyword collisions:** a future `sell all.<keyword>` can hit items in other categories ("shoes" matches several armor pieces; name rules are substrings too, which is why the template says "school bus", not "bus", which matches "a businesslike skirt"). Session 3 must verify that a keyword matches only the planned items against the whole inventory before sending any keyword command, or use object ids if the game accepts them (unverified).
- **CONSUMABLE exists because the user's Academy potions are flagged `nosell`.** Never let a `nosell` flag alone push a consumable into DISPOSE: the consumable check comes before the nosell check, and tests (`test_classify.lua`, "HAZARD") hold it there.
- The deep scan stops at the first timeout or reply-id mismatch, so a late reply can never be stored under the wrong item. The plan shows the rest as UNKNOWN.

## Classification order (invclean.classify)
First match wins:
1. flag K → KEPT
2. clean name in `protectNames` → PROTECTED
3. `unique == 1` or details flag `held` → PROTECTED
4. details `owner` → OWNED (needs destroy, never sold or sacrificed)
5. type in `protectedTypes` → PROTECTED
6. needed details (see `needsDetails`) but none → UNKNOWN "no details"
7. `sellNames` → SELL; `disposeNames` → DISPOSE
8. type in `consumableTypes` → CONSUMABLE (never planned)
9. details flag `nosell` → DISPOSE "nosell"; details value 0 → DISPOSE "value 0"
10. type in `gearTypes` → GEAR (gearPolicy "review") or SELL (gearPolicy "sell")
11. type in `sellTypes` → SELL
12. anything else (normally `reviewTypes`) → REVIEW

Differences from the Session 2 brief's list, both forced by its own expected results: "no details" moved before the name rules and gear (an armor item without details is UNKNOWN, and nothing is planned for SELL/DISPOSE/GEAR without owner/held having been seen); nosell / value 0 moved before gear (the nosell training boots are DISPOSE, not GEAR). `needsDetails(item)`: unkept, not protected by name or type, not a consumable type. Only top-level items are classified; bag contents and keys are never planned.

## Rules file
`<profile>/aard-invclean-data/rules.lua` returns `{ protectNames, sellNames, disposeNames, sellTypes, gearPolicy, [protectedTypes, consumableTypes, gearTypes, reviewTypes] }`. Template in `invclean.rules.TEMPLATE`, written when missing. Read again on every `invclean plan` (and `deep`, `rules`) in an empty environment. Names: case-insensitive substring of the clean name, `pat:` = Lua pattern on the clean name as is. Syntax/runtime error or any wrong value → one line and the defaults (which carry the template's protectNames). Unknown keys → warning only.

## Roadmap (not built yet)
- ~~**Session 2:** deep scan via `invdetails` with a cache; classify every unkept item; a rules file; `invclean plan`, a dry run.~~ Done in 0.2.0.
- **Session 3:** actions with clickable links and confirmation: sell (single or group), keep, and disposal of nosell items by drop + sacrifice (destroy for owned items); verify results by re-reading the inventory because `sell all` prints nothing for skipped items; an optional hook that asks aard-inveq for upgrade candidates before offering to sell armor, falling back gracefully if aard-inveq is not installed (through a Mudlet event or a guarded global check, never a `require`).
- **Session 4:** consumables dashboard (potions/pills/food grouped by effect, spell names via `showskill` with a cache file), low-stock warnings, key expiry alerts, polish.
