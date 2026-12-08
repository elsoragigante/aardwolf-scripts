# aard-invclean

A Mudlet (Lua) package for Aardwolf that helps clean up the inventory. It reads the inventory, the keyring, every container and (`invdetails`) the unkept items, prints a report and a **plan** of what your rules would sell, dispose of or leave alone. **Since 0.3.0 (Session 3) it can act**, one item at a time and by full object id only: `sell <id>`, `keep <id>`, `drop <id>` + `sacrifice <id>`. Nothing is sent until you click a link or type a command, batches ask for confirmation, and everything is checked again against a fresh `invdata` first. **Partly checked in Mudlet**: a `[keep]` and a `[sell]` click worked (fixtures 10, 11); batches, dispose, refusals and stop are not checked yet (see `docs/mudlet.md`).

## Commands (in Mudlet)

| Command | What it does |
|---|---|
| `invclean` | Sends `invdata`, then `keyring data`, then `invdata <id>` for each container found, one at a time, and prints the report |
| `invclean deep` | The scan, then `invdetails <id>` for each unkept item that needs it (not kept, protected or consumable), one at a time, cached |
| `invclean plan` | The scan and the deep scan, then the plan with links (see below). Read-only. `invclean plan all` expands every section |
| `invclean sell` / `invclean dispose` | Scan (+ cached deep scan), then list exactly the items that would be sold / dropped and sacrificed, with level, id, count and (sell) total list value, and `[confirm]` `[cancel]`. Sends nothing |
| `invclean confirm` / `invclean cancel` | Run / forget the listed batch. It expires after 60 s and is cancelled if a fresh scan shows any of its items changed |
| `invclean keep <id>` | Keep one item by object id (digits only), after the same checks |
| `invclean log` | Path of `actions.log` and its last 20 lines |
| `invclean refused` / `invclean refused clear` | Items a shop refused (planned as DISPOSE "shop refused") / forget them |
| `invclean rules` | Path of the rules file and a summary of what is loaded; creates the file from a template if missing |
| `invclean cache` / `invclean cache clear` | Cached item count, path and age / empty the cache |
| `invclean stop` | Abort a scan or the running actions at once (nothing more is sent) and cancel a pending batch |
| `invclean debug on` / `off` | On: the raw blocks stay on screen, and each command sent and block captured is echoed |
| `invclean help` | The command list |

The only game commands the package can send are the read-only `invdata`, `invdata <container id>`, `keyring data`, `invdetails <id>` and, since 0.3.0, `sell <id>`, `keep <id>`, `drop <id>`, `sacrifice <id>` with a full numeric object id. Anything else (`sell all`, keywords, `destroy`, `unkeep`, `get`, `put`, `give`, `confirm`, ...) is refused in code (`invclean.actions.isAllowed`, one gate in front of the one `send()`) and by the tests.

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

### The plan

`invclean plan` classifies every **top-level** item. Items inside bags are listed but never planned. Example (fixture 04, level 28, default rules; `[...]` are links):

```
invclean plan (dry run)
SELL (0)
DISPOSE (drop + sacrifice) (0)
OWNED (needs destroy, by hand only) (0)
GEAR (compare with eqcheck first) (15)
  a businesslike skirt x2  legs  lvl 22  score 10 [keep] [sell]
  a suit jacket  torso  lvl 33  score 30  (above your level) [keep] [sell]
  ...
REVIEW (1)
  a bright red ball  Trash [keep] [sell]
UNKNOWN (0)
CONSUMABLE (8): (!(Griffon's Blood)!), Master of Riddles x2, Academy Black Lotus Potion x2, ...
PROTECTED (2): Aylorian Academy canoe, Vladia's Shopping Bag
KEPT (2): Daily Blessing Campaign Reset Token, Daily Blessing Reset Token
In bags (not planned): 6 items
  ...
Keys on the keyring (not planned): 6
Totals: SELL 0, DISPOSE 0, OWNED 0, GEAR 15, REVIEW 1, UNKNOWN 0, CONSUMABLE 8, PROTECTED 2, KEPT 2
Dry run: nothing was sent except read-only commands.
Links act only when clicked; [sell these]/[dispose these] ask for confirmation first.
```

- SELL shows `list value`: the item's value from `invdetails`, **not** what a shop pays.
- DISPOSE: `nosell`, value 0, a `disposeNames` match, or "shop refused" (a shop said it was not interested). OWNED items need `destroy`, which stays manual: invclean never touches them.
- GEAR: wear location, level, score; `(above your level)` when GMCP gives your level.
- UNKNOWN: an item that needed `invdetails` and has none (timeout, or more than `deepMax` items).
- Identical lines collapse to `x2` (only when every shown field and the allowed links match); a link on such a line acts on one of them.

Classification, first match wins: kept (K) → protectNames → unique / `held` → owner → protected types (container, key, boat, ...) → no details (UNKNOWN) → shop refused (DISPOSE) → sellNames / disposeNames → consumable types (scroll, wand, stave, potion, drink, food, pill) → `nosell` / value 0 (DISPOSE) → gear types (GEAR, or SELL with gearPolicy "sell") → sellTypes (SELL) → REVIEW.

### Acting on the plan (0.3.0)

Links in the plan (Mudlet `echoLink`; nothing happens until you click):

| Where | Links |
|---|---|
| SELL header | `[sell these N]`: opens the confirmation screen (same as `invclean sell`) |
| DISPOSE header | `[dispose these N]`: opens the confirmation screen (same as `invclean dispose`) |
| SELL, DISPOSE lines | `[keep]` |
| GEAR, REVIEW, UNKNOWN lines | `[keep]`, plus `[sell]` / `[dispose]` only when allowed (no disabled links) |
| OWNED, PROTECTED, CONSUMABLE, KEPT | none |

A per-item click acts on that ONE item at once (the click is the confirmation). Batch links only show the list; `[confirm]` or `invclean confirm` runs it.

What may be done to what (checked again at execution, so a stale or crafted link cannot bypass it):

| Action | Allowed |
|---|---|
| keep | any top-level item that is not kept and not OWNED |
| sell | SELL, GEAR, REVIEW with cached `invdetails`; never `nosell` or value 0, unique, held, owned, kept, PROTECTED, CONSUMABLE, UNKNOWN |
| dispose (`drop <id>`, then `sacrifice <id>`) | DISPOSE, and GEAR/REVIEW that are `nosell` or value 0; with details; never kept, PROTECTED, OWNED, CONSUMABLE, unique, held |

Items in bags and keyring keys are never acted on.

Every action: a fresh scan; the item must still be at the top level with the same name, level and type as when it was listed, and must still pass the table above after classifying it again now. Then one command at a time, `actionDelayMs` apart; the sacrifice follows its drop the moment "You drop <name>." is seen. Each reply (the lines up to the next prompt) must be exactly the expected message for that item. On anything else (e.g. "You can't do that here."), on 3 s without a prompt, or on `invclean stop`, nothing more is sent and the summary shows what was done, what was not, and the raw reply. A drop whose sacrifice is not confirmed is reported as "may still be on the floor (check `look`)".

After a batch: items sold and total gold (from the "for N gold" replies), items the shop refused (remembered in `refused.lua`, so the next plan lists them under DISPOSE), items dropped and sacrificed, anything unrecognized; then a fresh scan reports anything that should be gone but is still carried.

Files in `<profile>/aard-invclean-data/`: `actions.log` (every command sent and every reply line during actions, timestamped; rotated to `actions.log.1` at about 200 KB), `unknown-replies.txt` (each unrecognized reply, to paste back so the parser can learn it, e.g. a rewarded sacrifice), `refused.lua`.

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
| `actionDelayMs` | 300 | Milliseconds between two actions (the sacrifice after its drop is never delayed) |

The 3 s reply timeout for actions is fixed and cannot be set.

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
| `invclean.plan` | `select(inventory, rules, cache, max)`, `model(scan, opts)`, `build(model, {all, links})`, `plain(lines)` |
| `invclean.actions` | `build(kind, id)` (the only maker of a mutating command), `isAllowed`, `isMutating`, `check(kind, item, details, verdict)`, `revalidate`, `judge(cmdKind, item, lines)`, `prepare`, `checkPending`, `confirmLines` |
| `invclean.execute` | `new{send, timer, cancelTimer, config, onLog, onUnknown}` → `run(steps, check, onDone)`, `feed(line)`, `stop()`; `summary(result)`, `verify(result, scan)` |
| `invclean.actionlog` | `new{path, unknownPath, now, maxBytes}` → `write(kind, text)`, `unknown(cmd, lines, why)`; `tail(path, n)` |
| `invclean.refused` | `new()`, `load(path)`, `:add(item, keeper, now)`, `:set()`, `:save(path)`, `:clear()` |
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
