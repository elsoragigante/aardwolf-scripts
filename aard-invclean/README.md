# aard-invclean

A Mudlet (Lua) package for Aardwolf that helps clean up the inventory. **Version 0.2.0 (Session 2) is still read-only:** it reads the inventory, the keyring, every container and (`invdetails`) the unkept items, prints a report, and prints a **dry-run plan** of what your rules would sell, dispose of or leave alone. It never sells, drops, sacrifices, keeps or moves anything.

## Commands (in Mudlet)

| Command | What it does |
|---|---|
| `invclean` | Sends `invdata`, then `keyring data`, then `invdata <id>` for each container found, one at a time, and prints the report |
| `invclean deep` | The scan, then `invdetails <id>` for each unkept item that needs it (not kept, protected or consumable), one at a time, cached |
| `invclean plan` | The scan and the deep scan, then the dry-run plan (see below). `invclean plan all` expands every section |
| `invclean rules` | Path of the rules file and a summary of what is loaded; creates the file from a template if missing |
| `invclean cache` / `invclean cache clear` | Cached item count, path and age / empty the cache |
| `invclean stop` | Abort a running scan or deep scan |
| `invclean debug on` / `off` | On: the raw blocks stay on screen, and each command sent and block captured is echoed |
| `invclean help` | The command list |

The only game commands the package can send are `invdata`, `invdata <container id>`, `keyring data` and `invdetails <id>`; anything else is refused in code (`invclean.scan.ALLOWED`) and by the tests.

### The report

An excerpt (fixtures 01 and 02):

```
invclean: inventory report (read-only)
Treasure (2)
  Daily Blessing Campaign Reset Token (K) [N]
Potion (6)
  Academy Healing Potion x2 [H]
Container (1)
  Vladia's Shopping Bag [GH]  6 items inside
      Trash (3)
        a fishing permit lvl 10
Keys (6)
  7 d 14:09   a gate key lvl 5
  13 d 19:43  a small golden key
Totals: 12 carried, 2 kept, 10 unkept, 6 in containers, 6 keys
```

- Items are grouped by type (in type-number order) with a count. Items with the same name, level and flags merge into one line with `x2`, `x3`...
- `(K)` marks kept items; `[NGHMC]` shows the other flags (Nolocate, Glowing, Humming, Magical, Cursed). `lvl N` is shown when the level is not 1.
- Each container's contents are indented under it, grouped the same way.
- Keys are sorted by time left (`days d HH:MM`); keys with less than `keyWarnDays` days left are red and marked `expires soon`.
- Totals: carried counts top-level items only; kept and unkept are among those.
- During a scan (debug off), the captured rows and bare prompts are hidden; a tag that shares the prompt's line is cut and the prompt kept; lines with any other text are never touched.

### The plan (dry run)

`invclean plan` classifies every **top-level** item. Items inside bags are listed but never planned. Example (fixture 04, level 28, default rules):

```
invclean plan (dry run)
SELL (0)
DISPOSE (drop + sacrifice later) (0)
OWNED (needs destroy) (0)
GEAR (compare with eqcheck first) (15)
  a businesslike skirt x2  legs  lvl 22  score 10
  a suit jacket  torso  lvl 33  score 30  (above your level)
  ...
REVIEW (1)
  a bright red ball  Trash
UNKNOWN (0)
CONSUMABLE (8): (!(Griffon's Blood)!), Master of Riddles x2, Academy Black Lotus Potion x2, ...
PROTECTED (2): Aylorian Academy canoe, Vladia's Shopping Bag
KEPT (2): Daily Blessing Campaign Reset Token, Daily Blessing Reset Token
In bags (not planned): 6 items
  ...
Keys on the keyring (not planned): 6
Totals: SELL 0, DISPOSE 0, OWNED 0, GEAR 15, REVIEW 1, UNKNOWN 0, CONSUMABLE 8, PROTECTED 2, KEPT 2
Dry run: nothing was sent except read-only commands.
```

- SELL shows `list value`: the item's value from `invdetails`, **not** what a shop pays.
- DISPOSE: `nosell` or value 0 (drop + sacrifice, in a later version). OWNED items need `destroy`.
- GEAR: wear location, level, score; `(above your level)` when GMCP gives your level.
- UNKNOWN: an item that needed `invdetails` and has none (timeout, or more than `deepMax` items).
- Identical lines collapse to `x2`. The plan never suggests a command.

Classification, first match wins: kept (K) → protectNames → unique / `held` → owner → protected types (container, key, boat, ...) → no details (UNKNOWN) → sellNames / disposeNames → consumable types (scroll, wand, stave, potion, drink, food, pill) → `nosell` / value 0 (DISPOSE) → gear types (GEAR, or SELL with gearPolicy "sell") → sellTypes (SELL) → REVIEW.

### Rules file

`<profile>/aard-invclean-data/rules.lua`, created from a commented template by `invclean rules` or the first `invclean plan`, and read again by every plan:

```lua
return {
  protectNames = { "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus" },
  sellNames = { },            -- e.g. "ball", or "pat:^a smart" (Lua pattern)
  disposeNames = { },
  sellTypes = { },            -- e.g. { 10 } for Trash
  gearPolicy = "review",      -- or "sell"
  -- protectedTypes, consumableTypes, gearTypes, reviewTypes: optional overrides
}
```

Names are case-insensitive substrings of the clean name (so `"bus"` would also match "a **bus**inesslike skirt"; the template says `"school bus"`); `pat:` entries are Lua patterns. A syntax error or a wrong value prints one line and the defaults are used.

### Settings

Optional file `<profile>/aard-invclean-data/config.lua`, read at install / profile load:

```lua
return { keyWarnDays = 5 }
```

| Setting | Default | Meaning |
|---|---|---|
| `keyWarnDays` | 3 | Highlight keys with less time left than this |
| `timeout` | 5 | Seconds to wait for each block |
| `sendDelay` | 0.25 | Minimum seconds between commands |
| `promptPattern` | `^%[%d+/%d+hp .-%] >` | Lua pattern for the game prompt |
| `deepDelayMs` | 150 | Milliseconds between two `invdetails` commands |
| `deepMax` | 80 | At most this many `invdetails` per run; rerun to continue (cached items are skipped) |

Unknown keys and wrong types are reported and ignored.

## Layout

| Path | What |
|---|---|
| `src/invclean/` | Pure Lua 5.1 modules, no Mudlet APIs |
| `mudlet/main.lua` | The Mudlet glue: one trigger, the `invclean` alias, timers, printing, cleanup |
| `tools/` | `build.lua` (makes the package), `packager.lua` (used by the build and the tests; holds the version) |
| `tests/` | `run.lua`, helpers and tests |
| `fixtures/` | Raw captured game output (see `fixtures/README.md`). Never edited |
| `docs/formats.md` | The output formats as learned from the fixtures, and what is unconfirmed |
| `docs/mudlet.md` | Mudlet APIs used, install/uninstall, manual checklist |

## Modules

| Module | Main functions |
|---|---|
| `invclean.itemdata` | `parse(text)` → `{ blocks, notes }`; `parseLine(line, containerId)`, `parseTag(line)`, `find(parsed, kind, containerId)`, `TYPE_NAMES` |
| `invclean.invdetails` | `parse(text)` → `{ items, notes }`; `parseBlock`, `parseHeader`, `timerSeconds` |
| `invclean.messages` | `keepAdded`, `sold`, `valueQuote`, `notInterested`, `dropped`, `notImpressed`, `parse(line)` |
| `invclean.showskill` | `parseHeader(line)`, `parse(text)` → `{ { sn, name }, ... }` |
| `invclean.invfilter` | `parse(text)` → `{ status, rows, keyring, error }`; `parseRow(line)` |
| `invclean.capture` | `new{...}` → `expect(kind, meta)`, `feed(line)` → consumed, hide; `timeout`, `tick`, `cancel` |
| `invclean.scan` | `new{send, timer, cancelTimer, clock, config, onEvent}` → `scan(onDone)`, `deep(items, {onItem}, onDone)`, `stop()`, `feed(line)`; `ALLOWED`, `isAllowed(cmd)` |
| `invclean.rules` | `defaults()`, `load(path)` → rules, message, warnings; `validate`, `ensureFile`, `matchName`, `summary`, `TEMPLATE` |
| `invclean.classify` | `needsDetails(item, rules)`, `classify(item, details, rules, ctx)` → `{ category, reason }`; `CATEGORIES` |
| `invclean.cache` | `new()`, `load(path)` → cache, warning; `:get(item)`, `:put(item, details, now)`, `:save(path, now)`, `:count()`, `:clear()` |
| `invclean.plan` | `select(inventory, rules, cache, max)`, `model(scan, opts)`, `build(model, {all})`, `plain(lines)` |
| `invclean.report` | `model(scanResult, config)`, `build(model)`, `plain(lines)`, `formatTime(seconds)`, `HELP` |
| `invclean.screen` | `decide(line, opts)` → `"keep"`, `"delete"` or `"strip", text` |
| `invclean.colors`, `invclean.util`, `invclean.config` | Helpers and settings (copied from aard-inveq) |

## Build and test

```bash
luajit aard-invclean/tests/run.lua
```

```bash
luajit aard-invclean/tools/build.lua
```

The build writes `aard-invclean/build/aard-invclean.mpackage` (not committed). Install it with Mudlet's Package Manager; see `docs/mudlet.md`.
