# Mudlet: APIs used and how the package behaves

Checked on 2026-12-07 against the Mudlet wiki (Manual: Mudlet_Packages, Mudlet_Object_Functions, UI_Functions, Networking_Functions, File_System_Functions, Miscellaneous_Functions, Event_Engine, Lua_Functions) and Mudlet's source on GitHub (`src/Host.cpp`, `src/dlgPackageManager.cpp`, `src/dlgPackageExporter.cpp`, `src/XMLexport.cpp`, branch `development`).

## What the package contains

One script folder `aard-inveq` holding one script `inveq`. The script creates its trigger and alias at run time (`tempRegexTrigger`, `tempAlias`) and keeps their ids in the global `inveq`. Temp items have no names in the editors, so they cannot clash with other packages; the only global is `inveq`, and named event handlers use the user name `inveq`.

## API use

| API | Used for | Verified |
|---|---|---|
| `tempRegexTrigger("^", code)` | catch-all line trigger | Docs: returns an id; the docs' own example uses `"^"` to match every line |
| `killTrigger(id)` | teardown | Docs: true, or false if gone |
| `line` | current line in the trigger | Docs |
| `deleteLine()` | hide captured lines | Docs: "purely visual - triggers will still fire on the line". Also: text `echo()`ed while a line is processed is appended to that line and is lost if the line is deleted (seen in the first real test: the scan summary vanished). Output from triggers and timers is therefore printed from a `tempTimer(0, ...)` |
| `tempAlias(regex, code)`, `killAlias(id)`, `matches[2]` | `inveq ...` alias | Docs |
| `tempTimer(seconds, fn[, repeating])`, `killTimer(id)` | delays, timeouts, recorder tick | Docs: fractional seconds allowed, `repeating` since 4.0 |
| `send(cmd, false)` | game commands, not echoed | Docs: skips alias matching |
| `echo(text)` | output | Docs |
| `getEpoch()` | clock (seconds, with milliseconds) | Docs |
| `getMudletHomeDir()` | profile directory | Docs |
| `io.open`, `lfs.mkdir` | recordings | `io.open` used in wiki examples; the wiki says Mudlet includes LuaFileSystem, but no page shows `lfs.mkdir` |
| `registerNamedEventHandler("inveq", "uninstall", "sysUninstallPackage", fn)` | cleanup on uninstall | Docs: same handler name replaces the old one. Falls back to `registerAnonymousEventHandler` on Mudlet versions without it |
| `deleteNamedEventHandler` | teardown | Docs |
| `package.preload` / `require` | modules inside the script | Standard Lua 5.1 |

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

## Still not verified

- Whether Mudlet's own uninstall would remove temp triggers, aliases and timers by itself. The package does not depend on it: its `sysUninstallPackage` handler kills them first.
