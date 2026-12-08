# aard-invclean: notes for future sessions

## Goal
A Mudlet package for Aardwolf that helps clean up the inventory: what to keep, sell or dispose of. Done (Session 1, 0.1.0): parsers for every captured format, a read-only scan (`invdata`, `keyring data`, `invdata <id>` per container) and the `invclean` report. Not run in Mudlet yet: the manual checklist in `docs/mudlet.md` is the next step.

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
- Tests: `luajit aard-invclean/tests/run.lua`; add `tests/test_<name>.lua` and list it in `tests/run.lua`. `tests/fakemudlet.lua` runs the built script; `tests/mock.lua` is a virtual-time transport for the scanner.

## Safety (read before adding any command)
- Every command leaves through `Scanner:sendSafe`, which allows only `invclean.scan.ALLOWED`. Session 1 allows `invdata`, `invdata <id>`, `keyring data`. `tests/test_safety.lua` fails on anything else and counts the `send(` calls in the source. A later session that adds commands must widen the allowlist deliberately and update that test.
- `sell all` sells EVERYTHING unkept, including valuable unflagged items such as the user's bag (value 2000). Any future sell action must send explicit per-item or per-keyword commands, never a bare `sell all`, and must refuse to act on kept items.
- Items inside bags are not known to be protected from `sell all` / `drop all`. Do not assume they are.
- Sacrifice removed a worthless item even when the reply was "not impressed". A rewarded-sacrifice message has not been captured.
- `sell all` prints nothing for items it skips: verify any action by re-reading the inventory.
- Type 10 "Trash" includes things the user wants (permits, passes, ID cards). Never treat a type as disposable by itself.

## Roadmap (not built yet)
- **Session 2:** deep scan via `invdetails` with a cache; classify every unkept item as sellable / nosell / owned / protected; a rules file (keep-by-name protect list, since type 10 "Trash" includes things the user wants such as permits and passes); `invclean plan`, a dry run that lists what a rule set would do.
- **Session 3:** actions with clickable links and confirmation: sell (single or group), keep, and disposal of nosell items by drop + sacrifice (destroy for owned items); verify results by re-reading the inventory because `sell all` prints nothing for skipped items; an optional hook that asks aard-inveq for upgrade candidates before offering to sell armor, falling back gracefully if aard-inveq is not installed (through a Mudlet event or a guarded global check, never a `require`).
- **Session 4:** consumables dashboard (potions/pills/food grouped by effect, spell names via `showskill` with a cache file), low-stock warnings, key expiry alerts, polish.
