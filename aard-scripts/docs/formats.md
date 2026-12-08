# Game output formats (source of truth)

Every fact here comes from a capture in `fixtures/` unless it says otherwise. "Synthetic" means a test line written by hand from the documentation, not seen in the game yet.

## The prompt

```
[833/833hp 609/609mn 957/957mv 0qt 954tnl] >
[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] >
```

- Any number of bonus indicators `[*...*] ` can come before the prompt proper (`aard.prompt` skips them, then applies `promptPattern`, default `^%[%d+/%d+hp .-%] >`). Only `[*Daily Blessing*]` has been seen.
- Output often shares the prompt's line: `[...] > You put Academy Refresh Potion into Vladia's Shopping Bag.`, `[...] > {invdata 3887193971}` (container_01).
- A line containing the prompt is never deleted while it carries other text. A capture tag on it (`[...] > {eqdata}`: in Mudlet every opening tag of a read after the first arrives this way, mudlet_01) deletes the whole line while our own read runs, like a bare prompt; otherwise only the tag is cut out (`selectString` + `replace("")`) and the prompt stays.

## Data rows (`invdata`, `invdata <id>`, `eqdata`, `keyring data`, `{invitem}`)

`objectid,flags,itemname,level,type,unique,wear-loc,timer` (`help invdata`). The name may contain commas: the first 2 fields are taken from the left, the last 5 from the right (parser copied from aard-invclean).

| Block | Opening / closing | Notes |
|---|---|---|
| carried | `{invdata}` / `{/invdata}` | top level only: bag contents are NOT in it (container_01); worn items are not in it; keys are not in it |
| bag contents | `{invdata <bag id>}` / `{/invdata}` | rows carry their flags, K included (container_01) |
| worn | `{eqdata}` / `{/eqdata}` | wear-loc is the slot number (aard-inveq fixtures) |
| keyring | `{keyring}` / `{/keyring}` | the timer is seconds until expiry |

- Names in `invdata`/`eqdata`/`keyring` carry Aardwolf color codes (`@C`, `@x226`, ...). Names in `{invitem}` rows carry NONE (invmon_01, invmon_02). The model keeps the colored `rawName` it already has when the clean name is the same.
- Timers: the model stores `timerAt = floor(now + timer)` when the row is read (`nil` for `-1`), so the time left stays right as the clock moves. A timer read again within `timerToleranceSec` (120) keeps its first expiry.

## invmon

`help invmon` (the brief's summary; the help file itself is not in this repository): `invmon` makes the game print one tag per inventory change.

### The toggle (invmon_01)

`invmon` is a toggle. The reply states the NEW state:

```
You will now see inventory update tags.
You will no longer see inventory update tags.
```

The handshake (`aard.toggle`): send `invmon`, read the reply; if it names the other state, send `invmon` once more. No recognizable reply within `invmonTimeout` (5 s) → no-events mode when turning on. The reply to our own send, its blank line and its bare prompt are hidden; a toggle the user types stays on screen (the state is still noted).

Unconfirmed: whether the setting survives logging out (the handshake works either way); whether it is per character.

### `{invmon}action,objectid,containerid,wear-loc`

One tag per event, on its own line in every capture.

| Action | Meaning (help) | Seen | Model effect |
|---|---|---|---|
| 1 | removed (was worn) | invmon_01: `{invmon}1,4000542723,-1,23` (wear-loc = the slot it left) | wearloc -1, top level |
| 2 | worn | invmon_01: `{invmon}2,4000542723,-1,23` | wearloc = the tag's |
| 3 | removed from inventory (given, dropped, sold) | synthetic | delete (with a container's contents) |
| 4 | added to inventory | invmon_02 (loot) | see "Adding an item" |
| 5 | taken out of a container | invmon_01: `{invmon}5,<item>,<bag>,-1` | top level; flags and dirty untouched |
| 6 | put into a container | invmon_01: `{invmon}6,<item>,<bag>,-1` | into the bag; flags and dirty untouched |
| 7 | consumed (quaffed, eaten, rotted) | synthetic | delete |
| 8 | (not documented) | never | treated as unknown |
| 9 | put into the vault | synthetic | removed, remembered in `model.vault` |
| 10 | removed from the vault | synthetic | like 4 (restored from the vault copy while the row is awaited) |
| 11 | put into the keyring | synthetic | onto the keyring |
| 12 | taken from the keyring | synthetic | top level |

### The order quirk

The tag comes BEFORE its message for put, get and remove, but AFTER it for wear (invmon_01); for loot both `{invitem}` and `{invmon}4` come BEFORE `You get ... from the corpse` (invmon_02). Tags are therefore handled on their own and never tied to a message line.

### `{invitem}<row>`

The item's full row, names without color codes.

- Seen after `keep` / `unkeep` (invmon_01) with the updated flags (`KH` after keep, `H` after unkeep): an update of a known item. No `{invmon}` comes with it.
- Seen for each looted item, right before its `{invmon}4` (invmon_02).
- `put` / `get` produce no `{invitem}`.

### Adding an item (action 4)

Real order (invmon_02): `{invitem}<row>` THEN `{invmon}4,<id>,-1,-1`. The row is the upsert, the tag the confirmation. Either half alone (synthetic tests):

- a row for an id the model does not have, with no `{invmon}4/10` within `invitemWaitSec` (2 s): the item stays, marked dirty, refresh requested;
- `{invmon}4` with no row: a dirty stub, the row is awaited for `invitemWaitSec`, then refresh requested;
- `{invmon}4` first, row after: the row completes the stub (not dirty).

A row for a KNOWN id is a plain update (keep/unkeep) and needs no confirmation.

### Confirmed: the keep flag survives container moves

container_01 (invmon off): `keep`, `put <id> <bag>`, `invdata <bag>` shows `3887164451,KH,...` in the bag, `get`, `invdata` shows `3887164451,KH,...` at the top level. So actions 5 and 6 update only the location; they never change flags and never mark the item dirty.

### Unknown and malformed

- An action code not in the table, or a tag that does not match `{invmon}<int>,<digits>,<int>,<int>` / an `{invitem}` row that does not parse: logged, the model is marked `uncertain`, and the next verify (or `ensure`) does a full rescan. A malformed tag is NOT hidden.
- An event for an id the model does not know (1, 2, 5, 6, 11, 12): a dirty stub where the event puts it, and a refresh. For 3, 7, 9 there is nothing to remove and nothing is requested.

### Screen

`{invmon}` / `{invitem}` lines are deleted when the line holds nothing else and no prompt; otherwise only the tag text is cut out. A line with any other text is never deleted (`tests/test_screen.lua`).

### Unrelated lines

`Global Quest: ...`, `INFO: 1 minute of bonus experience remaining.`, gold and experience lines appear between commands; they produce no tags and are never touched.

### Autosacrifice reply (for Session C)

`The Foundation gives you 13 gold coins for the earth covered corpse of a lizardman hunter.` (invmon_02) has exactly the shape of a rewarded item sacrifice (`The Foundation gives you 6 gold coins for a bright orange suit.`, aard-invclean fixtures 12/13). A reply parser for a mutating `sacrifice <id>` must match the item NAME being sacrificed, never only the sentence shape: an autosacrifice arriving during an action would otherwise be taken as its reply.

## Interaction with aard-invclean (installed side by side)

Mudlet's `deleteLine()` is visual only: every trigger still sees the line. aard-invclean's executor judges the reply to `keep/sell/drop/sacrifice <id>` strictly (every non-blank line must be an expected message), so with invmon on, `{invitem}` after `keep` and (presumably) `{invmon}3` after sell/drop/sacrifice would make it stop with "unrecognized reply". Therefore `autoInvmon` does not turn invmon on while the global `invclean` exists (one line says so; `invmonWithInvclean = true` overrides). `aard invmon on` still works; turn it off before invclean acts. Session C removes the problem.

## eqcheck's reads (Session B)

`wearable`, `compare <slot> wearable` and `invdetails <id>` are parsed exactly as aard-inveq parsed them (modules `eq_wearable`, `eq_compare`, `eq_invdetails`, `eq_capture`, copied unchanged). The full description with examples is aard-inveq's `docs/formats.md`; the captures are copied to `fixtures/from-inveq/`. In short:

- `wearable`: rows `num keyword [ description ]: wearflag`; no end marker (the first other line ends the table). Slots 0-27, 30, 32. Shared wear flags: ear, neck, medal, wrist, finger, wield.
- `compare <slot> wearable`: header `Comparing worn '...'`, fixed-width table (first column width from the dash line), `** This Item **` = the worn item, a capitalized slot keyword in the first column = the item worn in the paired slot; names cut at 30 characters (never a key). Ends at `[ N items listed ]` (then a `See 'compare ...` footer), `No matching items found.`, or `You have nothing worn on your <text>.` (may share the prompt's line).
- `invdetails <id>`: `{invdetails}` ... `{/invdetails}` with `{invheader}` (pipe fields; 6 = wear flag name, 14 = score), `{statmod}`, `{weapon}`, `{container}`.
- In Mudlet the opening line of a reply often shares the previous prompt's line (`[...] > {invdetails}`, `[...] > Comparing worn ...`). During our own read a prompt line carrying only a block tag is deleted whole (0.1.1), and so is one carrying our reply's header (`Num Keyword ...` of `wearable`, `Comparing worn '...'`: 0.2.1, seen in Mudlet: the wearable header was left on the prompt's line after the first eqcheck of a session). One carrying other text (`You have nothing worn ...`, a tell) is kept, as in aard-inveq.
- Unconfirmed (from aard-inveq): the paired-slot label for medals and weapons; `compare <slot> wearable containers` (bags are not searched).

Learned in Mudlet (0.2.2 checklist step 8, console copy, 2026-12-08): the [wear] link's paired form `wear <id> neck1`, sent while neck1 held another item and neck2 was empty, made the game swap in neck1:

```
[...] > You remove Aylorian Academy training cloak from your neck.
You wear (Polished) The Amulet of Rolack around your neck.
```

So `wear <id> <slot>` on an occupied slot removes what is there first (the removed item goes to the inventory) and does not fall back to the empty sibling slot.

## Still unconfirmed

- invmon actions 3, 7, 9, 10, 11, 12 (and whether selling/giving/dropping all use 3).
- Whether buying from a shop prints the same `{invitem}` + `{invmon}4` pair as looting.
- Whether `{invitem}` ever appears for other changes (enchanting, timers, flags changing on their own).
- Whether a tag can share a line with other text (handled, never seen).
- Whether the invmon setting persists across logins.
- Whether quest rewards, crafting or item decay produce tags.
