# Mudlet: APIs used, install, manual test

aard-scripts uses the same Mudlet APIs as aard-invclean, in the same way (the glue in `mudlet/main.lua` is adapted from it), plus three event names. Those APIs were checked against the Mudlet wiki and source for aard-inveq (`../aard-inveq/docs/mudlet.md` has the citations) and run in Mudlet by the older packages. **0.1.0 was run in Mudlet once (fixtures/mudlet_01_session_a_checklist.txt): checklist steps 1-3, 5, part of 6 (remove/wear only), 7 and invmon off passed; the leftover prompts it showed during `aard scan` are fixed in 0.1.1.** Not yet run: `selectString`/`replace` on a line with other text, `sysDisconnectionEvent`, uninstall.

## What the package contains

One script folder `aard-scripts` holding one script `aard`. At run time it creates one catch-all trigger and one alias (`aard ...`), and three named event handlers (user `aard`: `uninstall`, `level`, `disconnect`). The only global is `aard` (marked `aard._package = "aard-scripts"`); if a global `aard` that is not ours exists, the script prints one line and does nothing else.

## API use

| API | Used for | Verified |
|---|---|---|
| `tempRegexTrigger("^", code)`, `killTrigger` | catch-all line trigger | as aard-invclean |
| `line`, `deleteLine()` | hide tag lines, captured rows, our toggle reply and bare prompts while busy | as aard-invclean; deleteLine is visual only (every trigger still sees the line) |
| `selectString(text, 1)`, `replace("")`, `deselect()` | cut a tag out of a line with other text (the prompt) | UI_Functions docs; **not run in Mudlet by any package yet** |
| `tempAlias`, `killAlias`, `matches[2]` | `aard` alias | as aard-invclean |
| `tempTimer`, `killTimer` | pacing, timeouts, toggle wait, refresh delay, deferred output | as aard-invclean |
| `send(cmd, false)` | one call, in `gateSend()`, which refuses all but `invdata`, `invdata <id>`, `eqdata`, `keyring data`, `invmon` | as aard-invclean |
| `echo` | output | as aard-invclean |
| `getEpoch()` | clock (seconds since the epoch, same base as `os.time()`) | Docs |
| `getMudletHomeDir()`, `lfs.mkdir` | `<profile>/aard-scripts-data/` (`config.lua`, `drift.log`) | as aard-invclean |
| `io.open`, `os.rename`, `os.remove`, `os.date` | drift.log append and rotation | standard Lua |
| `gmcp.char.status.level` + event `gmcp.char.status` | character level for gearGeneration | the same read as aard-inveq's level watch |
| event `sysDisconnectionEvent` | invmon state unknown, model uncertain, auto-enable re-armed | Mudlet wiki event list; **not run** |
| event `sysUninstallPackage` | teardown, and `invmon` sent once to turn the tags off when the package had them on | as aard-invclean |
| `registerNamedEventHandler` / `deleteNamedEventHandler` (fallback `registerAnonymousEventHandler` / `killAnonymousEventHandler`) | the three handlers | as aard-invclean |

## Build, install, uninstall

```bash
luajit aard-scripts/tools/build.lua
```

writes `aard-scripts/build/aard-scripts.mpackage`. Version: `VERSION` in `tools/packager.lua` only.

- **Install:** Package Manager → Install → `build/aard-scripts.mpackage`. `aard help` answers.
- **Upgrade:** uninstall, then install the new file. `aard-scripts-data/` survives.
- **Uninstall:** Package Manager → Uninstall. If the package had turned invmon on, it sends `invmon` once (you see `You will no longer see inventory update tags.`), so tags never reach the screen without the trigger that hides them.

## Manual checklist

Done in 0.1.0 (mudlet_01): 1, 2, 3, 5, 6 for remove/wear, 7, `aard invmon off`. Still open: 4's count comparison with `inv` / `eq` / `keyring list` / `look in bag`, 4's "no prompts left over" (0.1.1), 6 for put/get, keep/unkeep and loot/buy, 8, 10, 11, and whether the error console stayed clean.

1. Install alongside aard-inveq and aard-invclean. Error console clean. With aard-invclean installed, after the first prompt expect one `[aard] invmon not turned on: aard-invclean is installed ...` line.
2. Check the old packages still work: `eqcheck` and `invclean plan` give their usual output with no raw `{invdata}`/`{eqdata}` lines.
3. `aard status`: not scanned yet, counts 0, invmon state.
4. `aard scan`: one `scanning ...` line, then `scan done (N reads): ...`. No raw blocks on screen. Compare the counts with `inv` (carried), `eq` (worn), `keyring list` (keys) and `look in bag` (each bag).
5. `aard invmon on` → `invmon is on ...`, no reply line left on screen; `aard invmon status`.
6. In game, with invmon on: `remove` and `wear` an item; `put` a potion in a bag and `get` it back; `keep` and `unkeep` it; pick up loot or buy something. No `{invmon}`/`{invitem}` line may stay on screen; every message line must stay. Then `aard events` lists each event, and `aard status` shows the events applied and 0 dirty.
7. `aard verify`: `verify: no drift`. (Drift means an event was missed: paste `<profile>/aard-scripts-data/drift.log` back.)
8. Type `invmon` yourself twice: the replies stay on screen and `aard invmon status` follows them.
9. Before any `invclean clean` / `dispose` / `[keep]`: `aard invmon off` (see docs/formats.md, "Interaction with aard-invclean").
10. `aard debug on`: tags stay visible and debug lines appear; `aard debug off`.
11. Uninstall: the `no longer` reply appears once; `aard` goes to the game; `lua aard` prints nil. Reinstall works. Error console clean.
