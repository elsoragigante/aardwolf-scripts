# aard-invclean

A Mudlet (Lua) package for Aardwolf that helps clean up the inventory. **Version 0.1.0 (Session 1) is read-only:** it reads the inventory, the keyring and every container, and prints one tidy report. It never sells, drops, sacrifices, keeps or moves anything.

## Commands (in Mudlet)

| Command | What it does |
|---|---|
| `invclean` | Sends `invdata`, then `keyring data`, then `invdata <id>` for each container found, one at a time, and prints the report |
| `invclean stop` | Abort a running scan |
| `invclean debug on` / `off` | On: the raw blocks stay on screen, and each command sent and block captured is echoed |
| `invclean help` | The command list |

The only game commands the package can send are `invdata`, `invdata <container id>` and `keyring data`; anything else is refused in code (`invclean.scan.ALLOWED`) and by the tests.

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
| `invclean.scan` | `new{send, timer, cancelTimer, clock, config, onEvent}` → `scan(onDone)`, `stop()`, `feed(line)`; `ALLOWED`, `isAllowed(cmd)` |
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
