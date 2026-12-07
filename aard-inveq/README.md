# aard-inveq

A Mudlet (Lua) package for Aardwolf that compares carried equipment with worn equipment and highlights upgrades, including items that fit a slot with nothing worn.

**Status:** parsing layer, data gathering (`inveq scan`) and a recorder for new fixtures. No upgrade analysis yet.

## Layout

| Path | What |
|---|---|
| `src/inveq/` | Pure Lua 5.1 modules. No Mudlet APIs, so they run anywhere |
| `mudlet/main.lua` | The Mudlet glue: one trigger, one alias, timers, file writing, cleanup. No logic of its own |
| `tools/` | `build.lua` (makes the package) and `packager.lua` (used by the build and the tests) |
| `docs/mudlet.md` | Which Mudlet APIs are used, and what was verified against the docs |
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
| `inveq.report` | `summary(scanResult)` → lines; `HELP` |
| `inveq.config` | Defaults: `timeout` 5 s, `sendDelay` 0.25 s, `ignore`, `promptPattern`, recorder times |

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
| `inveq scan` | `wearable` (first time only), `eqdata`, then `compare <slot> wearable` for each occupied slot, then `invdata`. Prints one line per slot: status, worn score, number of candidates |
| `inveq scan refresh` | The same, re-reading the `wearable` table |
| `inveq stop` | Abort a running scan or recording |
| `inveq debug on` / `off` | On: captured lines stay on screen. Off (default): they are hidden. Lines containing the prompt are never hidden |
| `inveq record <command>` | Send any command and save its raw output to `<profile>/aard-inveq-data/recordings/<timestamp>_<slug>.txt` |
| `inveq help` | The command list |

The last scan result is kept in `inveq.lastScan` (for `lua display(inveq.lastScan)`).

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
- **Uninstall:** Package Manager → select `aard-inveq` → Uninstall. The package's uninstall handler kills its trigger, alias and timers, stops a running scan and removes the `inveq` global. Recordings in `aard-inveq-data/` are kept.

## Reloading during development

Rebuild, then type this in Mudlet (it uses the `lua` alias that new Mudlet profiles have):

```
lua uninstallPackage("aard-inveq"); installPackage("/full/path/to/Aardwolf-scripts/aard-inveq/build/aard-inveq.mpackage")
```

Running the script again (saving it in the Script editor, or reloading the profile) first removes what the previous run created, so there are never two triggers or aliases. Don't edit the script in Mudlet: edit the repository and rebuild.
