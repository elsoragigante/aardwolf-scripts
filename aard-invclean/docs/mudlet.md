# Mudlet: APIs used, install, uninstall, testing

aard-invclean uses a subset of the Mudlet APIs aard-inveq uses, in the same way (the glue in `mudlet/main.lua` is adapted from aard-inveq's). Those APIs were checked against the Mudlet wiki and source on 2026-12-07 for aard-inveq (see `../aard-inveq/docs/mudlet.md` for the citations) and exercised in Mudlet by aard-inveq's manual checklist. 0.3.0 has been run in Mudlet for Session 3 checklist steps 1-3 and a single `[sell]` click (fixtures 10 and 11, December 2026): install, plan with links, a `[keep]` click, a manual `unkeep`, and a `[sell]` click at Xena's all worked, each followed by `verified`. The rest of the checklist (batches, dispose, refusal, stop, log, uninstall) is still open.

## aard-inveq (0.5.0)

`invclean plan` and `invclean clean` read the global `inveq` (aard-inveq's table) inside `pcall` and, when `inveq.api.version == 1`, call `inveq.api.getCandidates({}, callback)` (aard-inveq's `docs/api.md`). That is plain Lua between two packages' globals, no Mudlet API. invclean waits for the callback (at most `inveqTimeoutSec`, a `tempTimer`) before it sends its own `invdata`; while it waits every other invclean command that would scan says "waiting for aard-inveq". invclean also refuses to start any scan while `inveq.api.isBusy()` is true (eqcheck, a lookup or a recording running), so the two packages never have requests out at the same time from invclean's side.

Two `"^"` triggers (read from the code; not run in Mudlet together): each capture machine looks at lines only while one of its own requests is pending, so a `{invdata}` / `{eqdata}` / compare block the other package asked for is neither taken nor hidden nor edited (tests: `test_inveq.lua` "isolation", aard-inveq's `test_api.lua` "isolation"). `deleteLine()` by one package does not stop the other's trigger (Mudlet docs: purely visual). Not prevented: the user typing `eqcheck` while an invclean scan is already running; aard-inveq does not know about invclean.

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
| `send(cmd, false)` | called in one place, `gateSend()`, which refuses everything but the eight forms: `invdata`, `keyring data`, `invdata <id>`, `invdetails <id>`, `sell <id>`, `keep <id>`, `drop <id>`, `sacrifice <id>` | Docs. Sending from inside a trigger (the sacrifice right after the drop reply) is ordinary Mudlet use; not run by this package |
| `echoLink(text, code, hint, true)` | plan links, `[confirm]` / `[cancel]`; `code` is a Lua string `if invclean then invclean.click("sell", "<digits>") end` built only from fixed names and a digits-only id | Same call as aard-inveq's `[wear]` links (string code, `useCurrentFormat` true), which were clicked in Mudlet for aard-inveq. Not run by this package |
| `echo`, `fg(color)`, `resetFormat()` | report output; colors white, cyan, green, yellow, grey, red (all in Mudlet's `color_table`) | Docs / `GUIUtils.lua` (via aard-inveq) |
| `getEpoch()` | clock | Docs |
| `getMudletHomeDir()` | data folder `<profile>/aard-invclean-data/` (`config.lua`, `rules.lua`, `cache.lua`) | Docs |
| `lfs.mkdir(path)` | create the data folder before writing `rules.lua` / `cache.lua` | Mudlet ships LuaFileSystem as the global `lfs` (Mudlet wiki, "Lua libraries"). **Not run** by this package; guarded with `type(lfs) == "table"` and `pcall` |
| `io.open`, `os.remove`, `os.rename`, `os.date` | rules template, cache, `marks.lua`, `actions.log` (append, rotation), `unknown-replies.txt` | Standard Lua 5.1 |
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

Plain Lua, no frameworks. `tests/fakemudlet.lua` (copied from aard-inveq) runs the generated package script with stand-ins for the APIs above; `tests/test_glue.lua` replays fixture 01 through it line by line; `tests/test_deep.lua` replays fixture 04 with invdetails replies (deep scan, cache, stop, timeout, plan, rules); `tests/test_safety.lua` fails if anything but the eight allowed forms is sent (the scanner: only the four read-only ones), feeds hostile strings to the gate, and checks the source has exactly three guarded send paths (the gate, `Scanner:sendSafe`, `Executor:sendAction`) and no mutating command text outside `actions.build`. Session 3: `test_actions.lua` (allowlist, category matrix, revalidation, replies, pending batches), `test_execute.lua` (the queue with scripted replies in virtual time), `test_actionlog.lua`, `test_actions_glue.lua` (links, clicks, confirm/cancel/expiry/invalidation, stop, refusals, logs through the package script and a fake game whose inventory changes).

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

### Session 3 (0.3.0): the first mutating commands

Do these in order and stop at the first surprise; `invclean stop` aborts at any time, and `invclean log` shows what was sent. Your inventory per the fixtures: kept tokens, Griffon's Blood, canoe, Master of Riddles x2, the shopping bag and the Academy potions; the training boots are gone; loot comes from the next hunt.

1. **Install and help.** Uninstall 0.2.0, install `build/aard-invclean.mpackage`. Error console clean; `invclean help` lists sell, dispose, confirm, cancel, keep `<id>`, log, refused and stop.
2. **Plan and links.** `invclean plan`. Links appear only as listed in the README table: `[keep]` on SELL/DISPOSE lines; `[keep]` and `[sell]` (and `[dispose]` only for nosell/value-0 gear) on GEAR/REVIEW/UNKNOWN lines; **no links** on OWNED, PROTECTED, CONSUMABLE, KEPT (the bag, canoe, potions, tokens). Hover a link: the hint names the item and its id. Nothing is sent by the plan itself (`invclean log` shows nothing new). The Academy potions (nosell) must be under CONSUMABLE and must never appear under DISPOSE.
3. **One keep by id.** Pick one unkept, harmless item from the plan (if everything is still kept, do this after the hunt in step 4) and type `invclean keep <its id>` (or click its `[keep]`). Expect: `checking the item against a fresh invdata`, then `Kept:` with the item, then `verified`. `inv` shows `(K)` on it. This is the first by-id command: if the reply is anything else the package stops and prints it; paste it back. Then type `unkeep <the item's name or id>` **by hand** (invclean never sends unkeep) and check `inv`.
4. **A sell batch after the hunt.** Go to a shop (Xena bought skirts and the ball in fixture 06). By default armor is GEAR, not SELL: to get a SELL batch, add a cheap item to `sellNames` in `rules.lua` (e.g. `"bright red ball"`) or set `sellTypes = { 10 }`, then `invclean plan`. Click `[sell these N]`: the confirmation lists every item with level and id, the count and the total list value (marked as not the shop price). Nothing is sent. Click `[cancel]`: `sell batch cancelled`. Click `[sell these N]` again, then `[confirm]`: one `sell <id>` per item, the summary `Sold N items for G gold`, then `verified`. Compare your gold before/after with G, and `inv` with the list.
5. **A nosell item through `[dispose these N]`.** When a nosell or value-0 item that is not a consumable shows up under DISPOSE (like the training boots were), click `[dispose these N]`, check the list (potions, bag, canoe must not be in it), `[confirm]`. Expect `drop <id>` immediately followed by `sacrifice <id>`, the summary `Dropped and sacrificed:`, `verified`, and `look` shows nothing left on the floor. If the god rewards the sacrifice, the package stops with "may still be on the floor": check `look`, and paste the line from `unknown-replies.txt` back.
6. **An item the shop refuses.** Use `[sell]` on an item the current shop may not buy (another shop type, or an item type it does not trade). Expect `Refused by the shop (next plan: DISPOSE, shop refused)`; `invclean plan` now lists it under DISPOSE "shop refused". If another shop would have bought it, `invclean refused clear` forgets the list.
7. **`invclean stop` mid-batch.** With at least three items in a batch (raise `actionDelayMs` to 2000 in `config.lua` and reload to have time), `[confirm]` and type `invclean stop` after the first item. Expect `Stopped by invclean stop.`, `Not sent (N):` with the rest, and that `inv` still has them.
8. **`invclean log`.** The path and the last 20 lines: `SEND sell <id>`, `RECV ...` with the replies, `RESULT ...`. Also open `unknown-replies.txt` if anything stopped.
9. **Clean up.** Error console clean; uninstall (no `invclean` alias, `lua invclean` prints `nil`), reinstall; `aard-invclean-data/` keeps `rules.lua`, `cache.lua`, `refused.lua`, `actions.log`.

### Results so far (0.3.0)

- Steps 1-3: done (fixture 10). The plan showed links only on GEAR lines; the parts bag and rusted key (PROTECTED) and the kept items had none. `keep 4001790719` was sent once, replied "Keep status added to Some Bellybutton lint." with the NOTE, and was verified; `unkeep lint` by hand worked.
- Step 4, single item only: a `[sell]` click sent `sell 4001790719` and got "You sell Some Bellybutton lint to Master Weaponsmith Xena for 50 gold." (fixture 11). The `[sell these N]` / `[confirm]` / `[cancel]` path is still untested (SELL was empty: armor is GEAR by default).
- Step 5: done with a `disposeNames` rule (fixture 13). `invclean dispose` listed exactly the lvl 7 suit; `confirm` sent `drop 4001805058` then `sacrifice 4001805058` at once. The god rewarded it (3 gold), a reply 0.3.0 did not know: it stopped, warned "may still be on the floor", and `look` showed the suit was gone. Since this fix the reward and `crumbles into dust` are accepted (fixtures 12, 13).
- Seen: one or two bare prompts stay on screen during each fresh scan and after the reply. Cosmetic.

### 0.4.0: the workflow (not yet run in Mudlet)

Do these in order with your real inventory and stop at the first surprise; `invclean stop` aborts at any time. Take `"bright orange suit"` out of `disposeNames` first if it is still there.

1. **Install and help.** Uninstall 0.3.0, install `build/aard-invclean.mpackage` (0.4.0). Error console clean. `invclean help` shows the 7-step loop and plan, clean, mark, unmark, dispose, keep, marks, stop, log.
2. **After a hunt.** Run `eqcheck` and wear your upgrades. Then `invclean plan`. Check:
   - the top line `[clean up: sell everything eligible]  [dispose marked (N)]`, then one sentence explaining the loop;
   - sections in this order: SELL, GEAR, REVIEW, REFUSED, UNKNOWN, MARKED FOR DISPOSAL, OWNED, then one line each for CONSUMABLE, PROTECTED, KEPT;
   - GEAR shows wear location, level, score, and "(above your level)" where it applies;
   - `[keep]` and `[mark for disposal]` on SELL/GEAR/REVIEW lines; only `[keep]` on UNKNOWN; no links on your bag, canoe, potions, tokens, parts bag or rusted key;
   - any nosell or value-0 loot is already under MARKED FOR DISPOSAL with reason `nosell` / `value 0`, and the Academy potions are still under CONSUMABLE.
   Click `[keep]` on one harmless item: `Kept:` then `verified`. `unkeep` it by hand afterwards if you like.
3. **The clean screen, cancelled.** Type `invclean clean`. Check the list: grouped by category, name, level, id, score and "(above your level)" for gear, the count, the total list value labelled NOT the shop price, and "Gear is included: run eqcheck and keep your upgrades first." when gear is in it. Nothing from MARKED, UNKNOWN, KEPT, PROTECTED or CONSUMABLE. Click `[cancel]`: `clean cancelled; nothing was sent`.
4. **Clean in a shop.** At Xena's, `invclean clean`, then `[confirm]`. One `sell <id>` per item; `Sold N items for G gold`; `verified`. Compare your gold and `inv`. `invclean log` shows no `drop` or `sacrifice`.
5. **A refused item.** When a shop answers "is not interested in ..." for something that looks sellable (a nosell item is marked automatically and never offered, so this needs an item this shop rejects), the summary lists it under REFUSED with `[keep]` and `[mark for disposal]`. `invclean plan` shows it under REFUSED with the keeper and how long ago. Click `[mark for disposal]` (or `[mark all N for disposal]`, then `[confirm]`): it moves to MARKED FOR DISPOSAL with reason `refused by <keeper>`, and nothing is sent to the game. **This is the first time the by-id refusal reply is seen: paste it back.**
6. **Dispose.** Anywhere quiet: `invclean dispose`. The list shows every marked item with its reason and "These items will be dropped and sacrificed. This cannot be undone." `[confirm]`: `drop <id>` then `sacrifice <id>` per item, a rewarded sacrifice or a crumble counts as done, `Dropped and sacrificed (G gold)`, `verified`. Check `look` (nothing on the floor) and `inv`. `invclean marks` then shows only what is left.
7. **Outside a shop.** Away from any shop, `invclean clean`, `[confirm]`. It must stop at the first reply (`Stopped: unrecognized reply after 'sell <id>'` with the raw line) with nothing further sent and nothing dropped. **Paste that reply back** (it is also in `unknown-replies.txt`).
8. **Stop, log, marks.** With three or more items in a clean list (raise `actionDelayMs` to 2000 in `config.lua` and reload to have time), `[confirm]` and type `invclean stop` after the first: `Stopped by invclean stop.`, `Not sent (N)`. Then `invclean log` (path and last 20 lines) and `invclean marks` (counts per reason; `invclean marks clear` only asks for `invclean marks clear confirm`).
9. **Clean up.** Error console clean; uninstall (no `invclean` alias, `lua invclean` prints `nil`), reinstall; `aard-invclean-data/` keeps `rules.lua`, `cache.lua`, `marks.lua`, `actions.log`.

### 0.5.0: the aard-inveq hook (not yet run in Mudlet)

1. **Both packages.** Uninstall the old aard-inveq and aard-invclean. Build (`luajit aard-inveq/tools/build.lua`, `luajit aard-invclean/tools/build.lua`) and install both 0.5.0 packages. `inveq help`, `eqcheck` and `eqcheck deep` behave and look exactly as before.
2. **Plan with aard-inveq.** `invclean plan`: first `asking aard-inveq which gear is an upgrade ...`, then the plan with `GEAR - inveq upgrade / empty-slot candidates (N)` between SELL and GEAR, each line with level, score and `upgrade for <slot> (+N)` or `fills empty <slot>`, `[keep]` and `[mark for disposal]`, and `inveq could not check: above` when that applies. No eqcheck report or "eqcheck: scanning" on screen, and no stray `{eqdata}` / compare tables.
3. **Clean screen.** `invclean clean`: the candidates are not in the list; a line `Excluded (inveq says these may be upgrades): N` lists them by name, level and id; no "Gear is included" reminder. `[cancel]`.
4. **Without aard-inveq.** Uninstall aard-inveq only. `invclean plan`: exactly one line `aard-inveq not available (not installed): gear was not checked for upgrades`, then the 0.4.0 plan (no candidate section; the candidates are under GEAR). `invclean clean` shows the two `!! ... !!` reminder lines when gear is in the list; `[cancel]`. Reinstall aard-inveq.
5. **Clean in a shop with a candidate.** At a shop with at least one candidate carried, `invclean clean`, `[confirm]`: everything else is sold, the candidate is still in `inv` afterwards, `verified`.
6. **Error console** clean in every step. Uninstall and reinstall both packages.

### aard-inveq 0.5.1: the shield and the second slot (not yet run in Mudlet)

1. Uninstall aard-inveq, build and install 0.5.1 (aard-invclean stays 0.5.0).
2. With your shield worn and `second` empty, `eqcheck` shows under Empty slots `second: skipped (a shield is worn; dual wield would remove it)` instead of the weapon list (e.g. the Trusty Aylorian Sword).
3. `invclean plan` lists that sword under GEAR, not in the inveq candidate section; `invclean clean` offers it (`[cancel]` unless you want it sold).
4. Remove the shield: `eqcheck` lists the sword for `second` again, and `invclean plan` shows it as a candidate. Wear the shield again.

## Still not verified

- 0.5.0: everything in the checklist above; two packages' `"^"` triggers together in one profile; how the console looks while inveq scans for invclean (it hides its captured lines as during eqcheck).

- Everything above, in Mudlet, for this package.
- A shop's "not interested" reply to `sell <id>`, and the reply to `sell <id>` outside a shop (the other by-id replies are confirmed: fixtures 10, 11, 13).
- 0.4.0 in Mudlet beyond the plan and one clean run (fixture 14, checklist steps 2-4): a refusal, marks, bulk dispose, stop.
- The bare prompts left on screen during scans: `deleteLine()` on a bare prompt line seems not to remove it in Mudlet (fixtures 10, 11, 13 show them during scans, when the package tries to delete them). Not changed in 0.4.0: hiding them needs a look at how Mudlet delivers GA-terminated prompt lines to triggers.
- The reply to `sell <id>` outside a shop and to `keep <id>` on a kept item (unknown: they stop the queue and are written to `unknown-replies.txt`).
- Whether a channel or market line can arrive between a command and its prompt (it would stop the queue as an unrecognized reply: safe, but annoying in busy areas).
- The batch confirmation screen's `[confirm]` / `[cancel]` links (plan links were clicked and worked).
- `lfs.mkdir` and writing files in the profile folder from this package.
- GMCP `char.status.level` field name and type on Aardwolf (assumed from `help gmcp`).
- How the game answers `invdetails <id>` for an id it does not know (assumed: no `{invdetails}` block, so the deep scan times out and stops).
- `selectString`/`replace("")` on the prompt's line (also open for aard-inveq).
- With GA prompts, whether a bare prompt seen by the trigger is later joined by more text on the same screen line (the package only deletes lines that are a bare prompt at trigger time).
