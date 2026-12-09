# Mudlet: APIs used, install, manual test

aard-scripts uses the same Mudlet APIs as aard-invclean, in the same way (the glue in `mudlet/main.lua` is adapted from it), plus three event names. Those APIs were checked against the Mudlet wiki and source for aard-inveq (`../aard-inveq/docs/mudlet.md` has the citations) and run in Mudlet by the older packages. **0.1.0 was run in Mudlet once (fixtures/mudlet_01_session_a_checklist.txt): checklist steps 1-3, 5, part of 6 (remove/wear only), 7 and invmon off passed; the leftover prompts it showed during `aard scan` are fixed in 0.1.1.** Not yet run: `selectString`/`replace` on a line with other text, `sysDisconnectionEvent`, uninstall.

**0.2.0-0.2.1 (Session B, eqcheck) were run in Mudlet, checklist steps 1-5:** coexistence, the shim (`inveq.api.version` 1), the first eqcheck (report identical to aard-inveq's for the same character, fixtures/mudlet_01), the cached second one (with invmon off: only `invdata` + `eqdata` sent, `read 2 scopes: +0 -0 ~0`, the dim line), remove/wear shield (both rescanned), `eqcheck deep` (the removed shield found for the empty slot from invdetails). 0.2.0 left `[...] > Num Keyword ...` on screen (fixed in 0.2.1); with every invdetails cached, 0.2.1 printed `eqcheck deep: looking up ...` after the report (fixed in 0.2.2; aard-inveq had the same order). Step 6 (`eqcheck fresh`: wearable + 24 compares, same report) and 7 (`invclean plan` answered by the shim; its four leftover prompts are aard-invclean's own, as in Session A) passed with 0.2.1. Step 8 with 0.2.2: the neck1 upgrade got its `[wear]` link and the click sent `wear 3999840769 neck1` after the hidden `invdata`; the game swapped the items (docs/formats.md); the second click re-read the inventory and refused with `[inveq] [wear] not sent: you no longer carry 3999840769; run eqcheck again`, nothing sent. Open: 9 (waits for the next level). 10 (error console, uninstall/reinstall of 0.2.x) skipped by the user. Everything below marked "as aard-inveq" was run there by aard-inveq 0.4-0.5.1 in the same way; the new parts are the coexistence check, the `inveq` shim seen by aard-invclean, the guarded [wear] click and the import.

## What the package contains

One script folder `aard-scripts` holding one script `aard`. At run time it creates one catch-all trigger, the alias `aard ...` and, unless aard-inveq is installed, the aliases `eqcheck ...` and `inveq ...`; four named event handlers (user `aard`: `uninstall`, `level`, `disconnect`, `connect`). Globals: `aard` (marked `aard._package = "aard-scripts"`; if a global `aard` that is not ours exists, the script prints one line and does nothing else) and, unless aard-inveq is installed, `inveq` (the compatibility shim, marked `inveq._package = "aard-scripts"`, no `teardown`).

## API use

| API | Used for | Verified |
|---|---|---|
| `tempRegexTrigger("^", code)`, `killTrigger` | catch-all line trigger | as aard-invclean |
| `line`, `deleteLine()` | hide tag lines, captured rows, our toggle reply and bare prompts while busy | as aard-invclean; deleteLine is visual only (every trigger still sees the line) |
| `selectString(text, 1)`, `replace("")`, `deselect()` | cut a tag out of a line with other text (the prompt) | UI_Functions docs; **not run in Mudlet by any package yet** |
| `tempAlias`, `killAlias`, `matches[2]` | `aard` alias | as aard-invclean |
| `tempTimer`, `killTimer` | pacing, timeouts, toggle wait, refresh delay, deferred output | as aard-invclean |
| `send(cmd, false)` | one call, in `gateSend(cmd, purpose)`, which passes only the read forms (`invdata`, `invdata <id>`, `eqdata`, `keyring data`, `invmon`, `wearable`, `compare <slot> wearable`, `invdetails <id>`) and, with purpose `"wear"`, `wear <id>` / `wear <id> <slot>` | as aard-invclean / aard-inveq |
| `echoLink(text, code, hint, true)` | the [wear] link; `code` is the Lua string `if aard and aard.eqWear then aard.eqWear(n) end` (aard-inveq's was `send("wear <id>", false)`) | as aard-inveq (signature read in Mudlet's source); the new code string **not run** |
| `fg(color)`, `resetFormat()` | the colored report; the dim cache line uses `dim_grey` | as aard-inveq (`dim_grey` is in `color_table`) |
| event `sysConnectionEvent` | forget the level (no level-up on login), clear the eq caches (another character) | as aard-inveq |
| `io.open` (write), `lfs.mkdir` | `aard-scripts-data/recordings/`, `aard-scripts-data/inveq-import.lua` | as aard-inveq's recorder |
| `echo` | output | as aard-invclean |
| `getEpoch()` | clock (seconds since the epoch, same base as `os.time()`) | Docs |
| `getMudletHomeDir()`, `lfs.mkdir` | `<profile>/aard-scripts-data/` (`config.lua`, `drift.log`) | as aard-invclean |
| `io.open`, `os.rename`, `os.remove`, `os.date` | drift.log append and rotation | standard Lua |
| `gmcp.char.status.level` + event `gmcp.char.status` | character level for gearGeneration; the level-up reminder and `eqcheck deep` read it as aard-inveq did (`char`/`Char`, `status`/`base`) | as aard-inveq |
| event `sysDisconnectionEvent` | invmon state unknown, model uncertain, auto-enable re-armed | Mudlet wiki event list; **not run** |
| event `sysUninstallPackage` | teardown, and `invmon` sent once to turn the tags off when the package had them on | as aard-invclean |
| `registerNamedEventHandler` / `deleteNamedEventHandler` (fallback `registerAnonymousEventHandler` / `killAnonymousEventHandler`) | the three handlers | as aard-invclean |

## Build, install, uninstall

```bash
luajit aard-scripts/tools/build.lua
```

writes `aard-scripts/build/aard-scripts.mpackage`. Version: `VERSION` in `tools/packager.lua` only.

- **Install:** Package Manager → Install → `build/aard-scripts.mpackage`. `aard help` answers.
- **Upgrade:** uninstall, then install the new file. `aard-scripts-data/` survives. Checked in Mudlet's source (development branch, December 2026): `Host::installPackage` refuses a package whose name is already installed (only the Package Manager's repository "update" path uninstalls first), so installing over an older version from a file does not work. The name starts from the file name and is replaced by the one read from `config.lua` (the `mpackage` field, as Mudlet's own exporter writes it; that `getPackageConfig` reads exactly this field was not seen verbatim). Release files are named `aard-scripts-<version>.mpackage` and rely on that: not yet tried in Mudlet; the first release's step 5 in `docs/releasing.md` checks that the Package Manager lists `aard-scripts`.
- **Uninstall:** Package Manager → Uninstall. If the package had turned invmon on, it sends `invmon` once (you see `You will no longer see inventory update tags.`), so tags never reach the screen without the trigger that hides them.

## Coexistence with aard-inveq

Mudlet runs the package scripts in the order of the script tree (install order). Either order is handled:

- aard-inveq first (its `inveq` global exists, without our `_package`): our eq module does not load; one line `[aard] aard-inveq is installed: uninstall it to use the built-in eqcheck; the old eqcheck keeps working`. No `eqcheck`/`inveq` alias of ours, `inveq` untouched.
- aard-scripts first: our shim is in `inveq`; aard-inveq's script then calls `inveq.teardown` if it is a function (the shim has none) and replaces `inveq`. At the next `eqcheck`/`inveq`/link/record our code sees the foreign `inveq`, prints the same line once and removes its two aliases. Until then both packages' `eqcheck` aliases exist; the first one typed switches ours off silently (only the old one answers). **Not run.**
- Migration: uninstall aard-inveq, restart Mudlet. (Not tried: whether uninstalling aard-inveq while aard-scripts is loaded leaves anything; a restart makes sure.)

## Manual checklist, Session B (0.2.0)

You have aard-scripts 0.1.1, aard-inveq 0.5.1 and aard-invclean 0.5.0 installed. Before step 1, save the output of an `eqcheck` from aard-inveq.

1. `luajit aard-scripts/tools/build.lua`; Package Manager: uninstall aard-scripts 0.1.1, install `build/aard-scripts.mpackage` (0.2.0) **with aard-inveq still installed**. Expect exactly one `[aard] aard-inveq is installed: ...` line (and, if you have an `aard-inveq-data/config.lua`, one `imported from aard-inveq-data/config.lua: ...` line). `eqcheck` prints aard-inveq's usual report; `lua inveq._package` prints nil (the old global).
2. Uninstall aard-inveq, **restart Mudlet**. No coexistence line. `lua inveq.api.version` prints `1`, `lua inveq._package` prints `aard-scripts`. `aard help` lists `eqcheck [deep|fresh]`.
3. `eqcheck`: `[inveq] eqcheck: scanning`, then the report. Compare it with the saved aard-inveq output on the same inventory: same lines.
4. `eqcheck` again: one dim `(using data from N s ago; eqcheck fresh to rescan)` line, then the same report. With `aard debug on` before it: no `sent:` debug line (with invmon off — it stays off while aard-invclean is installed — you see exactly `invdata` and `eqdata` sent when more than 10 s passed, and no compare). `aard debug off`.
5. `remove` (or `wear`) one item, then `eqcheck`: it rescans (compares sent; with invmon off after the invdata/eqdata refresh) and the report reflects the change.
6. `eqcheck fresh`: `wearable` and every compare again.
7. `invclean plan`: the inveq candidate section is there (the shim answers) and no stray `{...}` or bare prompts remain.
8. With `links = true` in `aard-scripts-data/config.lua` (reinstall or restart to load it): click a `[wear]` link on an upgrade (links are on upgrades only, as in aard-inveq). Expect `invdata` (hidden) then `wear <id>`; the item is worn. Click the same link again: `[inveq] [wear] not sent: ...` (it is worn now).
9. Level-up reminder: `[inveq] you reached level N, type eqcheck to look for upgrades` at your next level (cannot be tested before that; not on login).
10. Error console clean throughout. Uninstall aard-scripts: no `eqcheck` alias left, `lua inveq` prints nil, `lua aard` prints nil; reinstall works.

## Manual checklist, Session A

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
