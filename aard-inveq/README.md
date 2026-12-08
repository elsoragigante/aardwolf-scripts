# aard-inveq

A Mudlet (Lua) package for Aardwolf that compares carried equipment with worn equipment and highlights upgrades, including items that fit a slot with nothing worn.

**Status:** `eqcheck` lists upgrades and what fits empty slots; `eqcheck deep` also looks up carried items with `invdetails` for slots no compare covers. Also: data gathering (`inveq scan`) and a recorder for new fixtures. Since 0.5.0, a small read-only API for other packages: `inveq.api.getCandidates` returns the object ids `eqcheck` would list ([`docs/api.md`](docs/api.md)); aard-invclean uses it to keep upgrades out of `invclean clean`.

## Layout

| Path | What |
|---|---|
| `src/inveq/` | Pure Lua 5.1 modules. No Mudlet APIs, so they run anywhere |
| `mudlet/main.lua` | The Mudlet glue: one trigger, two aliases (`inveq`, `eqcheck`), timers, file reading and writing, printing, cleanup. No logic of its own |
| `tools/` | `build.lua` (makes the package) and `packager.lua` (used by the build and the tests) |
| `docs/mudlet.md` | Which Mudlet APIs are used, and what was verified against the docs |
| `docs/api.md` | The public API for other packages (`inveq.api`, version 1) |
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
| `inveq.capture` | `new{clock, promptPattern, timeout}` → machine: `expect(kind, meta)`, `feed(line)` → consumed, hide; `timeout(id)`, `tick(now)`, `cancel()` |
| `inveq.scan` | `new{send, timer, cancelTimer, clock, config}` → scanner: `scan(opts, onDone)`, `stop()`, `feed(line)` |
| `inveq.recorder` | `new{clock, idle, max}` → `start(cmd)`, `feed(line)`, `tick(now)`, `text()`; `slug`, `fileName` |
| `inveq.analyze` | `analyze(scanResult, config)` → `{ upgrades, empties, unchecked }`; `uncheckedSlots(analysis)`; `collapse(list, names, get)` (merge exact duplicates); `fullNames(scanResult)` |
| `inveq.deep` | `new{scanner, config}` → `run({unchecked, invdata, level, onProgress}, onDone)`; invdetails cache by object id |
| `inveq.report` | `build(analysis, scanResult, deepResult, config)` → colored lines (segments); `plain(lines)`; `summary(scanResult)`; `linkHint`; `HELP` |
| `inveq.screen` | `decide(line, {consumed, hide, busy, debug, promptPattern})` → `"keep"`, `"delete"` or `"strip", text` |
| `inveq.api` | `new{isBusy, scan, stop, analyze, timer, cancelTimer, clock, now}` → state with `public` (published as `inveq.api`: `version`, `getCandidates(opts, cb)`, `isBusy()`), `remember(analysis)`, `shutdown()`; `candidates(analysis)` → upgrades, emptySlot, unchecked |
| `inveq.levelwatch` | `new()` → `update(level)` → message on a level increase, else nil; `reset()` |
| `inveq.config` | Defaults (see below); `apply(cfg, overrides)`, `readOverrideFile(path)` |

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

## Commands (in Mudlet)

| Command | What it does |
|---|---|
| `eqcheck` | Runs a scan, then prints the report: **Upgrades** (slot, worn item and score → carried item, its level and score, `+gain`, object id), **Empty slots** (what fits, best first, borrowed from the compare table of an occupied slot with the same wear flag) and a line naming empty slots nothing covers |
| `eqcheck deep` | The same, then `invdetails <id>` for each carried item of a wearable type (one at a time, paced like a scan, progress every 10 items) to find items for those uncovered slots. Results are cached per object id until the package reloads |
| `inveq level` | The character level `eqcheck deep` filters by and where it came from (GMCP `char.status.level`, else the `characterLevel` setting, else unknown: no filtering, levels shown) |
| `inveq scan` | `wearable` (first time only), `eqdata`, then `compare <slot> wearable` for each occupied slot, then `invdata`. Prints one line per slot: status, worn score, number of candidates |
| `inveq scan refresh` | The same, re-reading the `wearable` table |
| `inveq stop` | Abort a running scan, `eqcheck`, `eqcheck deep` or recording |
| `inveq debug on` / `off` | On: everything stays on screen. Off (default): see "The console during a scan" below |
| `inveq record <command>` | Send any command and save its raw output to `<profile>/aard-inveq-data/recordings/<timestamp>_<slug>.txt` |
| `inveq help` | The command list |

A report line for a carried item reads `a make-shift shield (lvl 24) (35)  4000199195`: name, level, score, object id. Exact duplicates (same full name, level and score for the same slot) are one line with `x2` (`x3`, ...) and all their ids; with `links = true` the line shows the first id, the `[wear]` link wears that one, and its hover text lists every id.

### The console during a scan

While a scan, an `eqcheck deep` lookup or a recording runs (and `inveq debug` is off):

- Captured lines (`{eqdata}` blocks, compare tables, `invdetails`) are hidden.
- Lines that hold only the prompt are hidden. The prompt after the last reply stays.
- When a capture tag shares the prompt's line (`[833/833hp ...] > {eqdata}`), only the tag is cut; the prompt stays.
- A line with any other text after the prompt (`You have nothing worn on your ...`, a tell) is never hidden or edited.
- Recordings keep the reply itself on screen; only bare prompts are hidden.

### Level-up reminder

When the character's level goes up (GMCP `char.status`), the package prints `[inveq] you reached level N, type eqcheck to look for upgrades`. Not on login, after a reconnect, or when the level first becomes known (for example after installing while logged in). Turn it off with `levelHint = false`.

The last results are kept in `inveq.lastScan`, `inveq.lastAnalysis` and `inveq.lastDeep` (for `lua display(inveq.lastAnalysis)`).

Nothing is ever worn automatically. With `links = true`, each upgrade gets a `[wear]` link; clicking it sends `wear <id>` (with the slot keyword added for paired slots such as `neck1`/`neck2`, as in `wear <item> <wear-keyword>` from Aardwolf's `help wear`).

Scores are the game's compare scores, so they follow your `compare set` weights.

## Settings

Defaults are in `src/inveq/config.lua`. To change them without rebuilding, create `<profile>/aard-inveq-data/config.lua` (the profile folder is what `lua getMudletHomeDir()` prints):

```lua
return {
  minDiff = 5,          -- an upgrade must beat the worn score by at least this (default 1)
  maxPerSlot = 3,       -- upgrades listed per slot (default 3)
  maxEmpty = 3,         -- suggestions per empty slot group (default 3)
  ignoreSlots = { "sleeping" },       -- empty slots never reported
  ignoreEmptySlots = { "second" },    -- empty slots never suggested or listed (default {}), e.g. if you don't dual wield
  secondNeedsNoShield = true,         -- guardians only: a shield does not block second (default false)
  deepTypes = { 1, 3, 4, 5, 6, 7 },   -- invdata types eqcheck deep looks up
  characterLevel = 30,  -- used when GMCP gives no level (default: none)
  links = true,         -- clickable [wear] links (default false)
  levelHint = false,    -- no level-up reminder (default true)
}
```

`ignoreEmptySlots` must be a list of slot names (strings); anything else is ignored with one warning. Slots listed there are never suggested and nothing is printed about them; other packages see them in the API's `skipped` list with reason `"ignored"`.

### Dual wield (the empty `second` slot)

Aardwolf's `help dual wield`: there is no room for a shield or a held item while using two weapons, and dual wielding removes them. `help shields`: only guardians may wield a second weapon while wearing a shield. So while a shield is worn (or anything is held), `eqcheck` does not list weapons for an empty `second` slot; it prints one line instead:

```
Empty slots
  second: skipped (a shield is worn; dual wield would remove it)
```

(`an item is held` for the hold slot.) The slots are found by wear flag in the game's `wearable` table: `shield`, `hold`, and the second `wield` slot.

- **Guardians** (Paladin subclass) may use a shield with a second weapon. The package cannot tell reliably whether you are one, so nothing changes by itself: set `secondNeedsNoShield = true` to turn the shield rule off. A held item still blocks `second`.
- **Not checked:** the second weapon must weigh half of the first or less, and you need the dual wield skill. A weapon `eqcheck` lists for `second` may still fail for either reason.
- If you never dual wield, `ignoreEmptySlots = { "second" }` hides the slot entirely.

The file is read when the package loads (install, profile start, reinstall). It runs with no access to any function; unknown keys and values of the wrong type are skipped with a warning. It lives outside the package folder, so upgrades keep it.

Recordings go to `aard-inveq-data/`, not into the package's own folder `<profile>/aard-inveq/`, because Mudlet deletes the package folder when the package is uninstalled, and an upgrade is an uninstall.

## Package, not module

aard-inveq ships as a Mudlet **package** (`aard-inveq.mpackage`), installed with the Package Manager.

- A package is copied into the profile on install; the downloaded file can be deleted. Uninstalling removes every trigger, alias, timer and script tagged with the package name, and deletes the package folder.
- A module stays linked to its file, and Mudlet writes edits made in the editor back into that file. That suits sharing code between profiles, but for one profile it adds a file you must keep in place and that Mudlet may rewrite.
- Mudlet refuses to install a package whose name is already installed, so an upgrade can never leave two copies: uninstall, then install.

## Building

```bash
luajit aard-inveq/tools/build.lua
```

This writes `aard-inveq/build/aard-inveq.mpackage` (a zip holding `config.lua` and `aard-inveq.xml`). It needs the `zip` command. The package holds one script; the build puts every `src/inveq/*.lua` module into it as `package.preload["inveq.<name>"]`, so nothing in the package depends on Lua files on disk.

## Installing, upgrading, uninstalling

- **Install:** Mudlet → Toolbox → Package Manager (Alt+O) → Install → choose `aard-inveq.mpackage`. Or drag the file onto the Mudlet window.
- **Upgrade:** Package Manager → select `aard-inveq` → Uninstall, then install the new file.
- **Uninstall:** Package Manager → select `aard-inveq` → Uninstall. The package's uninstall handler kills its trigger, both aliases and its timers, removes its event handlers (uninstall, `gmcp.char.status`, `sysConnectionEvent`), stops a running scan and removes the `inveq` global. Recordings and the settings file in `aard-inveq-data/` are kept.

## Reloading during development

Rebuild, then type this in Mudlet (it uses the `lua` alias that new Mudlet profiles have):

```
lua uninstallPackage("aard-inveq"); installPackage("/full/path/to/Aardwolf-scripts/aard-inveq/build/aard-inveq.mpackage")
```

Running the script again (saving it in the Script editor, or reloading the profile) first removes what the previous run created, so there are never two triggers or aliases. Don't edit the script in Mudlet: edit the repository and rebuild.
