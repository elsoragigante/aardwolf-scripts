# aard-inveq

A Mudlet (Lua) package for Aardwolf that compares carried equipment with worn equipment and highlights upgrades, including items that fit a slot with nothing worn.

**Status:** parsing layer and tests only. There are no Mudlet triggers or aliases yet.

## Layout

| Path | What |
|---|---|
| `src/inveq/` | Pure Lua 5.1 modules. No Mudlet APIs, so they run anywhere |
| `tests/` | Plain-Lua test runner (`run.lua`), helpers (`testlib.lua`) and tests |
| `fixtures/` | Raw captured game output, one command per file (see `fixtures/README.md`) |
| `docs/formats.md` | The output formats, with examples |

## Modules

| Module | Main functions |
|---|---|
| `inveq.wearable` | `parse(text)` → `{ slots, byNum, byFlag, order }` |
| `inveq.itemdata` | `parseEqdata(text, wearable)`, `parseInvdata(text, wearable)`, `parseLine(line)` |
| `inveq.compare` | `parse(lines)` → `{ status, worn, candidates, listed }`; `endMarker`, `isEnd`, `isStart`, `parseRow` |
| `inveq.invdetails` | `parse(text)` → array of items with header fields, `statmods`, `stats`, `weapon`, `containers` |
| `inveq.slots` | `wearableFlagToSlots(flag, wearable)`, `emptySlots(wearable, eqdata, ignore)` |
| `inveq.colors` | `strip(s)` |
| `inveq.util` | `toLines`, `trim`, `splitPlain`, `blocks` |

Every parser accepts either a string or an array of lines.

## Running the tests

Install Lua 5.1 or LuaJIT. On macOS:

```bash
brew install luajit
```

Then, from any folder:

```bash
luajit aard-inveq/tests/run.lua
```

The exit code is 0 when all tests pass. `lua5.1 tests/run.lua` works too.
