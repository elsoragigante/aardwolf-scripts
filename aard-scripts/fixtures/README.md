# aard-scripts fixtures

Raw captures, pasted exactly as received (including the command echoes the user typed).

## invmon_01_put_get_keep_wear.txt

One session with `invmon` toggled on, then: `put <id> <bag id>`, `get <id> <bag id>`, `unkeep` (the item was
ALREADY unkept: the user had run `unkeep all.potion` earlier, so "is not kept" says nothing about put/get),
`keep`, `unkeep`, `remove shield`, `wear shield`, then `invmon` toggled off.

Observed facts:

- `invmon` is a toggle. Its reply says which state it switched to:
  `You will now see inventory update tags.` / `You will no longer see inventory update tags.`
- `{invmon}action,objectid,containerid,wear-loc` (one tag per event, on its own line):
  - put into bag: `{invmon}6,<item>,<bag>,-1`   get from bag: `{invmon}5,<item>,<bag>,-1`
  - remove worn item: `{invmon}1,<item>,-1,<wearloc>`   wear item: `{invmon}2,<item>,-1,<wearloc>` (shield = wear location 23)
- ORDER vs the message line is NOT consistent: the tag comes BEFORE the message for put, get and remove,
  but AFTER the message for wear. Never tie a tag to a message line.
- `keep` and `unkeep` emit `{invitem}<invdata-format row>` with the UPDATED flags (K present after keep, absent after unkeep).
  `{invitem}` names carry NO color codes (invdata names do).
- `get`/`put` produce no `{invitem}`.
- The prompt can carry a bonus-indicator prefix: `[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] > `.
  Earlier captures had no prefix: `[833/833hp 609/609mn 957/957mv 0qt 954tnl] > `.
- Unrelated lines (global quest, INFO bonus experience) appear between commands.

## container_01_keep_survives_put_get.txt

Taken with `invmon` OFF. `keep <id>`, `put <id> <bag id>`, `invdata <bag id>`, `get <id> <bag id>`, `invdata`, `unkeep <id>`.
Confirmed: the game accepts putting a KEPT item into a bag, the K flag is still present inside the bag
(`3887164451,KH,...` in `{invdata <bag id>}`) and still present after taking it out (`3887164451,KH,...` in `{invdata}`).
So container moves do NOT change the keep flag.
Also shows: `{invdata <id>}` rows include the K flag; a bag's contents appear in `{invdata <bag id>}` only, not in plain `invdata`.

## Not yet captured

Add events from loot or buying (invmon action 4), drop/sell/give (3), consume (7), vault (9, 10), keyring (11, 12).
