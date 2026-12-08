# Mudlet: APIs used, install, uninstall, testing

aard-invclean uses a subset of the Mudlet APIs aard-inveq uses, in the same way (the glue in `mudlet/main.lua` is adapted from aard-inveq's). Those APIs were checked against the Mudlet wiki and source on 2026-12-07 for aard-inveq (see `../aard-inveq/docs/mudlet.md` for the citations) and exercised in Mudlet by aard-inveq's manual checklist. **Nothing in this package has been run in Mudlet yet** (neither 0.1.0 nor 0.2.0).

## What the package contains

One script folder `aard-invclean` holding one script `invclean`. At run time the script creates one catch-all trigger (`tempRegexTrigger`) and one alias (`invclean ...`, `tempAlias`), and records their ids in the global `invclean`. The only global is `invclean`; the uninstall handler is registered as user `invclean`, name `uninstall`.

## API use

| API | Used for | Verified |
|---|---|---|
| `tempRegexTrigger("^", code)`, `killTrigger(id)` | catch-all line trigger, teardown | Docs (via aard-inveq); `"^"` seen matching every line in Mudlet for aard-inveq |
| `line` | current line in the trigger | Docs |
| `deleteLine()` | hide captured rows and, during a scan, bare prompts | Docs; text echoed from a trigger onto a deleted line is lost, so output goes through `tempTimer(0, ...)` (seen in Mudlet for aard-inveq) |
| `selectString(text, 1)`, `replace("")`, `deselect()` | cut a tag (`{keyring}`) from the prompt's line, keeping the prompt | UI_Functions docs (via aard-inveq). **Not yet run in Mudlet** by either package |
| `tempAlias(regex, code)`, `killAlias(id)`, `matches[2]` | `invclean` alias | Docs |
| `tempTimer(seconds, fn)`, `killTimer(id)` | pacing, timeouts, deferred output | Docs; seen in Mudlet for aard-inveq |
| `send(cmd, false)` | the only four commands sent: `invdata`, `keyring data`, `invdata <id>`, `invdetails <id>` | Docs |
| `echo`, `fg(color)`, `resetFormat()` | report output; colors white, cyan, green, yellow, grey, red (all in Mudlet's `color_table`) | Docs / `GUIUtils.lua` (via aard-inveq) |
| `getEpoch()` | clock | Docs |
| `getMudletHomeDir()` | data folder `<profile>/aard-invclean-data/` (`config.lua`, `rules.lua`, `cache.lua`) | Docs |
| `lfs.mkdir(path)` | create the data folder before writing `rules.lua` / `cache.lua` | Mudlet ships LuaFileSystem as the global `lfs` (Mudlet wiki, "Lua libraries"). **Not run** by this package; guarded with `type(lfs) == "table"` and `pcall` |
| `io.open`, `os.remove` | write the rules template and the cache, delete the cache | Standard Lua 5.1 |
| `gmcp.char.status.level` | character level for "(above your level)" in GEAR | Aardwolf GMCP `char.status` (from `help gmcp`, not captured here). Read inside `pcall`; absent GMCP means the remark is left out |
| `loadfile`, `setfenv`, `pcall` | settings file, run in an empty environment | Standard Lua 5.1 |
| `registerNamedEventHandler("invclean", "uninstall", "sysUninstallPackage", fn)`, `deleteNamedEventHandler` | cleanup on uninstall (falls back to `registerAnonymousEventHandler` / `killAnonymousEventHandler`) | Docs; aard-inveq's uninstall was checked in Mudlet |
| `package.preload` / `require` | the modules inside the script | Standard Lua 5.1 |

Object ids reach 4,001,915,203, above 2^31: the container command is built with `string.format("%.0f", id)`, not `%d` (which casts to a C `long`, 32-bit on Windows).

## Build, install, uninstall

```bash
luajit aard-invclean/tools/build.lua
```

writes `aard-invclean/build/aard-invclean.mpackage` (a zip of `config.lua` and `aard-invclean.xml`). The version is `VERSION` in `tools/packager.lua`, nowhere else.

- **Install:** Mudlet → Package Manager → Install → choose `build/aard-invclean.mpackage`. The script runs at once; `invclean help` should answer. Installing the same name twice is refused: uninstall first.
- **Upgrade:** uninstall `aard-invclean`, then install the new file. The settings file survives (it is outside the package folder).
- **Uninstall:** Package Manager → select `aard-invclean` → Uninstall. Mudlet raises `sysUninstallPackage` before removing the package; the handler kills the trigger, alias, timers and the handler itself, forgets the modules and clears the global `invclean`. `<profile>/aard-invclean-data/` is left in place.
- Running the script again (profile reload, saving it in the editor) tears down the previous run first, so nothing is duplicated.

## Testing

```bash
luajit aard-invclean/tests/run.lua
```

Plain Lua, no frameworks. `tests/fakemudlet.lua` (copied from aard-inveq) runs the generated package script with stand-ins for the APIs above; `tests/test_glue.lua` replays fixture 01 through it line by line; `tests/test_deep.lua` replays fixture 04 with invdetails replies (deep scan, cache, stop, timeout, plan, rules); `tests/test_safety.lua` fails if anything but `invdata`, `invdata <id>`, `keyring data` or `invdetails <id>` is sent.

## Manual checklist in Mudlet (not yet done)

1. Build, then install `build/aard-invclean.mpackage`. Expect no errors in the error console; `invclean help` lists the commands.
2. Type `invclean`. Expect `[invclean] reading inventory, keyring and containers`, then one report: groups by type with counts, `x2` merges, `(K)` marks, `lvl N` for items not level 1, each container's contents indented under it, keys sorted by time left, and the totals line. No `{invdata}`/`{keyring}` lines and no raw rows on screen; one prompt after the report.
3. Compare the report with `inv`, `keyring list` and `look in bag`: same items, same counts, same kept marks.
4. `invclean debug on`, then `invclean`: the raw blocks stay on screen and `debug sent:` / `debug captured:` lines appear. `invclean debug off` afterwards.
5. Check the error console for Lua errors.
6. Uninstall the package. `invclean` should no longer be an alias (it goes to the game), `lua invclean` prints `nil`, and no `invclean` trigger, alias or timer remains. Reinstall works.

### Session 2 (0.2.0)

7. `invclean rules`: prints the path `<profile>/aard-invclean-data/rules.lua` and says it was created from the template; open the file: the commented template with protectNames "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus".
8. `invclean deep`: one line `deep scan: reading N items with invdetails (M cached)`, then `deep scan done: ...`. No `{invdetails}`/`{invheader}`/`{statmod}` lines on screen; a tell or channel message arriving meanwhile stays visible. Run it again: `0 read, N cached`.
9. `invclean plan` on the current inventory: SELL, DISPOSE, OWNED, GEAR, REVIEW, UNKNOWN with items; CONSUMABLE / PROTECTED / KEPT one line each; `In bags (not planned)` with the bag contents; totals; `Dry run: nothing was sent except read-only commands.` Check every item against `inv` and `eqcheck`. Potions must be under CONSUMABLE, the bag and canoe under PROTECTED, armor above your level marked. `invclean plan all` expands the last three sections.
10. Edit `rules.lua`: add a `sellNames` entry (e.g. `"ball"`), rerun `invclean plan`: the item moves to SELL with `list value`. Break the syntax (delete a `}`), rerun: one `rules.lua has an error, using defaults: ...` line and the plan with defaults. Restore the file.
11. `invclean cache` (count, path, age), `invclean cache clear`, then `invclean cache` shows 0 items.
12. `invclean cache clear`, `invclean deep`, and `invclean stop` while it runs: `stopped (k of N read and cached)`, nothing more is sent.
13. Error console clean; uninstall and reinstall (steps 5-6). The data folder and its files stay.

## Still not verified

- Everything above, in Mudlet, for this package.
- `lfs.mkdir` and writing files in the profile folder from this package.
- GMCP `char.status.level` field name and type on Aardwolf (assumed from `help gmcp`).
- How the game answers `invdetails <id>` for an id it does not know (assumed: no `{invdetails}` block, so the deep scan times out and stops).
- `selectString`/`replace("")` on the prompt's line (also open for aard-inveq).
- With GA prompts, whether a bare prompt seen by the trigger is later joined by more text on the same screen line (the package only deletes lines that are a bare prompt at trigger time).
