# Mudlet: APIs used and how the package behaves

Checked on 2026-12-07 against the Mudlet wiki (Manual: Mudlet_Packages, Mudlet_Object_Functions, UI_Functions, Networking_Functions, File_System_Functions, Miscellaneous_Functions, Event_Engine, Lua_Functions) and Mudlet's source on GitHub (`src/Host.cpp`, `src/dlgPackageManager.cpp`, `src/dlgPackageExporter.cpp`, `src/XMLexport.cpp`, branch `development`).

## What the package contains

One script folder `aard-inveq` holding one script `inveq`. The script creates its trigger and its two aliases (`inveq ...`, `eqcheck [deep]`) at run time (`tempRegexTrigger`, `tempAlias`) and keeps their ids in the global `inveq`. Temp items have no names in the editors, so they cannot clash with other packages; the only global is `inveq` (0.5.0: with the public API table `inveq.api`, see `docs/api.md`), and named event handlers use the user name `inveq` (handler names `uninstall`, `level`, `connect`).

## API use

| API | Used for | Verified |
|---|---|---|
| `tempRegexTrigger("^", code)` | catch-all line trigger | Docs: returns an id; the docs' own example uses `"^"` to match every line |
| `killTrigger(id)` | teardown | Docs: true, or false if gone |
| `line` | current line in the trigger | Docs |
| `deleteLine()` | hide captured lines and, while busy, bare prompts | Docs: "purely visual - triggers will still fire on the line". Also: text `echo()`ed while a line is processed is appended to that line and is lost if the line is deleted (seen in the first real test: the scan summary vanished). Output from triggers and timers is therefore printed from a `tempTimer(0, ...)` |
| `selectString(text, 1)`, `replace("")`, `deselect()` | cut a capture tag (`{eqdata}`) from the prompt's line, keeping the prompt (0.4.0) | UI_Functions docs, read 2026-12-07: `selectString([windowName], text, number_of_match)`, "matched as a substring match" (no regex), "Returns position in line or -1 on error (text not found in line)"; `replace([windowName], with, [keepcolor])` replaces the selection (returns nil and an error when nothing is selected); `deselect([window name])` clears the selection. The docs' `replaceWildcard` is described as `selectString(matches[2], 1)` then `replace(...)`, i.e. the same calls from a trigger. Not documented: `replace("")` with an empty string specifically, so the code only calls `replace` after `selectString` found the text |
| `tempAlias(regex, code)`, `killAlias(id)`, `matches[2]` | `inveq ...` alias | Docs |
| `tempTimer(seconds, fn[, repeating])`, `killTimer(id)` | delays, timeouts, recorder tick | Docs: fractional seconds allowed, `repeating` since 4.0 |
| `send(cmd, false)` | game commands, not echoed | Docs: skips alias matching |
| `echo(text)` | output | Docs |
| `getEpoch()` | clock (seconds, with milliseconds) | Docs |
| `getMudletHomeDir()` | profile directory | Docs |
| `io.open`, `lfs.mkdir` | recordings | `io.open` used in wiki examples; the wiki says Mudlet includes LuaFileSystem, but no page shows `lfs.mkdir` |
| `registerNamedEventHandler("inveq", "uninstall", "sysUninstallPackage", fn)` | cleanup on uninstall | Docs: same handler name replaces the old one. Falls back to `registerAnonymousEventHandler` on Mudlet versions without it |
| `registerNamedEventHandler("inveq", "level", "gmcp.char.status", fn)` | level-up reminder (0.4.0) | Mudlet source (`src/TLuaInterpreter.cpp`, `parseJSON`, development branch, read 2026-12-07): the decoded message is stored in the `gmcp` table first, then events are raised for each part of the name, `gmcp.char` and then `gmcp.char.status`, with the server's case kept (no lowercasing of event names or table keys). Aardwolf sends `char.status` in lowercase (seen in Session 3) |
| `registerNamedEventHandler("inveq", "connect", "sysConnectionEvent", fn)` | forget the level on a new connection, so the login is not taken for a level-up | Event_Engine docs: "Raised when the profile becomes connected to a MUD", before GMCP is negotiated |
| `deleteNamedEventHandler(user, name)` | teardown, for each of the three handlers | Docs: returns true, or false if it did not exist |
| `package.preload` / `require` | modules inside the script | Standard Lua 5.1 |
| `fg(colorName)`, `resetFormat()` | colored report (Session 3) | `resetFormat([windowName])` verbatim in the UI_Functions docs. `fg`: examples `fg("red")`, `fg("gold")` on the wiki; the full signature entry and its C++ source were not read. Names used: white, grey, green, yellow, cyan, red, dim_grey; all present in `color_table` in Mudlet's `src/mudlet-lua/lua/GUIUtils.lua` (read verbatim) |
| `echoLink(text, command, hint, true)` | optional `[wear]` links (`links = true`) | Mudlet source `src/TLuaInterpreterUI.cpp` (development branch, read verbatim): `echoLink([windowName], text, command, hint, [useCurrentFormat])`; hint is required; command is a string of Lua code or a function; with four arguments a boolean fourth is the format flag. The package passes a Lua string `send("wear <id>", false)` |
| `gmcp.char.status.level` | character level for `eqcheck deep` | Mudlet docs (Supported_Protocols): GMCP data is stored in the `gmcp` table. Aardwolf's GMCP page: `char.status` and `char.base` both carry `level`, module names lowercase. Not verified: that Mudlet subscribes to Aardwolf's `char` module by default, and the table's key case (the code tries `char` and `Char`, `status` and `base`, and falls back to `characterLevel`) |
| `loadfile`, `setfenv`, `pcall` | settings file `aard-inveq-data/config.lua` | Standard Lua 5.1; the file runs with an empty environment |

## Two packages, two catch-all triggers (0.5.0)

aard-invclean also has a `"^"` trigger and sends `invdata` (and `invdata <id>`, `keyring data`, `invdetails <id>`). Read from the code of both packages:

- Each package's capture machine looks at a line only while one of its own requests is pending (`capture:wantsLines()`: a pending request, or the blank lines right after its own block). With nothing pending, a `{invdata}` block from the other package is neither taken nor hidden nor edited (`tests/test_api.lua`, "isolation"). inveq also never deletes a bare prompt unless it is itself busy.
- `deleteLine()` is visual only: the other package's trigger still fires on a line one package hides (Mudlet docs).
- What the code cannot rule out: both packages sending the same command at the same moment (a user typing `eqcheck` while `invclean plan` scans). The first `{invdata}` reply would go to whichever request was pending first. aard-invclean avoids this from its side: it waits for `inveq.api.getCandidates` before its own scan, and checks `inveq.api.isBusy()` before starting a scan. inveq does not know about aard-invclean and does not check it.

## Install, upgrade, uninstall (from `Host.cpp`)

- A `.mpackage` is a zip. It is unpacked into `<profile>/<package name>/`. The package name is `mpackage` from `config.lua` (otherwise the file name).
- Every `*.xml` at the zip's root is imported. Files in subfolders are not.
- Installing a name that is already installed is refused ("already installed"). The Package Manager's file dialog does not uninstall first; only its online repository does.
- Uninstall raises `sysUninstall` and then `sysUninstallPackage` (argument: the package name) **before** removing anything, then removes the triggers, timers, aliases, actions, scripts and keys tagged with the package name, then deletes `<profile>/<package name>/`.
- `sysLoadEvent` follows "all of the scripts, packages, and modules are installed"; scripts are also run when saved in the editor.

## Checked in Mudlet (2026-12-07, macOS, Aardwolf profile)

The manual checklist passed:
- The script runs right after install: `inveq help` worked without a profile reload.
- The `"^"` trigger sees every line. With GA, the prompt has no newline: the next reply's first line shares the prompt's line (`[...] > {eqdata}`). Such lines are kept on screen, as intended.
- `tempTimer` with a function works (delays, timeouts, deferred output, the recorder's tick).
- `lfs.mkdir` and `io.open` work: recordings are written under `<profile>/aard-inveq-data/recordings/`.
- The hand-written package XML imports cleanly.
- A second install of the same package is refused: "package aard-inveq is already installed".
- Uninstall removes the alias, the trigger and the `inveq` global; recordings in `aard-inveq-data/` survive; reinstalling works.
- Text echoed from a trigger onto a line that is then deleted is lost. Output from triggers and timers goes through `tempTimer(0, ...)`, which prints after the line.

## Checked in Mudlet: Session 3 (2026-12-07)

- Install of 0.3.0 and `inveq help` with the eqcheck lines: works.
- `eqcheck`: scan, then the report (4 upgrades, the `second` and medal2-4 entries, the "Not checked: above" line, the footer). Printed after the scan, nothing echoed onto a deleted line.
- `eqcheck deep`: 61 carried items looked up, progress every 10, report with the `above` entry and the deep summary.
- Settings file `aard-inveq-data/config.lua` (`links = true`, `minDiff = 5`): loaded at install. `fg`/`echoLink` with a string command work; the `[wear]` link shows its hint and sends only when clicked.
- GMCP: Mudlet fills `gmcp.char` on this profile without any setup. Keys are lowercase as Aardwolf sends them: `gmcp.char.status.level` and `gmcp.char.base.level` (both 28). `inveq level` reports `gmcp.char.status.level`. Also present: `char.base` (tier, remorts), `char.stats`, `char.maxstats`, `char.vitals`, `char.worth`.

## Still not verified

- 0.5.1: the dual-wield skip line in Mudlet with a shield worn, and that the suggestions come back when the shield is removed.

- 0.5.0: `inveq.api` has not been called in Mudlet yet: that `getCandidates` prints nothing on screen and its scan hides lines like `eqcheck` does; that two packages' `"^"` triggers both see every line (expected from the docs).

- Session 4: cutting `{eqdata}` from the prompt's line with `selectString`/`replace("")` inside the catch-all trigger (documented calls, not yet run in Mudlet). Hiding bare prompts with `deleteLine()` while busy: with GA, whether Mudlet ever runs triggers on a prompt that is later joined by more text on the same screen line.
- Session 4: the level-up reminder on a real level gain (needs a level up), and that no reminder appears on login.

- Session 3: that a literal `<` or `>` in item names prints correctly (the report uses `echo`, not `cecho`, so no tag parsing should happen).
- Whether Aardwolf's level limit for wearing matches `char.status.level` exactly (tier or remort bonuses). `eqcheck deep` drops items above that level; `inveq level` shows which level it uses.

- Whether Mudlet's own uninstall would remove temp triggers, aliases and timers by itself. The package does not depend on it: its `sysUninstallPackage` handler kills them first.
