# Aardwolf output formats (aard-invclean)

Everything here was read from the captures in `fixtures/` (one level 28 character, Mudlet console, December 2026). `fixtures/README.md` maps the files. Anything under **Unconfirmed** is a reading that fits the captures but has not been checked: don't build decisions on it without more captures.

## Prompt

```
[833/833hp 609/609mn 957/957mv 0qt 954tnl] > 
```

Lua pattern `^%[%d+/%d+hp .-%] >` (`config.promptPattern`). The prompt has no newline, so the next output often starts on the same line after `> ` (`[...] > {keyring}`, `[...] >      (Glow) (Hum) ... (1)`). Every parser strips a leading prompt first (`util.stripPrompt`).

## Color codes

Item names in `invdata`/`keyring` rows carry Aardwolf color codes. `invclean.colors.strip` (copied from aard-inveq) removes them:

| Code | Meaning | Seen |
|---|---|---|
| `@x` + 1-3 digits | xterm 256 color | `@x226`, `@x048` |
| `@` + letter | basic color | `@W`, `@w`, `@C`, `@c`, `@G`, `@g`, `@Y`, `@R`, `@M`, `@D` |
| `@@` | literal `@` | not seen; handled |

## `invdata`, `invdata <id>`, `keyring data` (and `eqdata`)

```
{invdata}
3997374231,NK,@WDaily Blessing @CCampaign Reset Token@w,1,6,1,-1,-1
3887193971,GH,@RVladia's @WShopping Bag@w,1,11,0,-1,-1
{/invdata}
{invdata 3887193971}
3996271343,NGH,@x226x|| @x048A MAGIC SCHOOL BUS @x226||x@w,1,20,1,-1,-1
{/invdata}
[833/833hp 609/609mn 957/957mv 0qt 954tnl] > {keyring}
4000542722,,a small golden key,1,13,0,-1,1194215
{/keyring}
```

Parser: `invclean.itemdata` (`parse`, `parseLine`, `parseTag`, `find`).

- Opening tags: `{invdata}`, `{invdata <container id>}`, `{keyring}`, `{eqdata}`. Closing: `{/invdata}` (also after a container listing: the id is not repeated), `{/keyring}`, `{/eqdata}`. An opening tag can follow a prompt on the same line.
- Row: `objectid,flags,itemname,level,type,unique,wear-loc,timer`. The first two fields are read from the left and the last five from the right; everything between is the name, so commas in names survive.
- **flags**: letters, possibly empty. From `help invdata`: N Nolocate, K Kept, M Magical, C Cursed, H Humming, I Invis, G Glowing; temporary E Envenomed, T Tempered, W Weakened. Seen: N, K, G, H. Sellability, ownership and `nosell` are **not** in these flags (only in `invdetails`).
- **name**: with color codes (`rawName`), cleaned (`name`). `||` appears inside a name (the magic school bus).
- **type**: number; names from `help invdata` (`itemdata.TYPE_NAMES`): 1 Light, 2 Scroll, 3 Wand, 4 Stave, 5 Weapon, 6 Treasure, 7 Armor, 8 Potion, 9 Furniture, 10 Trash, 11 Container, 12 Drink Container, 13 Key, 14 Food, 15 Boat, 16 Mob Corpse, 17 Player Corpse, 18 Fountain, 19 Pill, 20 Portal, 21 Beacon, 22 Gift Card, 23 Unused, 24 Raw Material, 25 Campfire, 26 Forge, 27 Runestone. Unknown numbers become `Type N`.
- **unique**: 1 or 0. **wear-loc**: -1 when not worn. **timer**: seconds until the item crumbles, -1 for none. Keys carry timers (e.g. 1194215 s = 13 d 19:43).
- One row per object: `inv` shows `( 2) name`, `invdata` two rows. Same-name items of different levels are separate rows.
- **Keys are not in `invdata`**; `keyring data` lists them (type 13).
- Items inside a container are listed only by `invdata <container id>`; their rows carry no marker of the container, so the parser sets `containerId` from the opening tag.

Seen counts: 01 `{invdata}` 12 rows (types: 6 ×2, 8 ×6, 11 ×1, 14 ×2, 15 ×1), 01 `{keyring}` 6, 02 `{invdata 3887193971}` 6, 04 `{invdata}` 28, 07 `{invdata}` 13.

## `invdetails <id>`

```
{invdetails}
{invheader}4001833296|22|Armor|22|20|legs|magic, anti-evil, v3||||2|||10
{statmod}Intelligence|1
{statmod}Mana|5
{/invdetails}
```

Parser: `invclean.invdetails` (`parse`, `parseBlock`, `parseHeader`, `timerSeconds`). Sent by the deep scan since Session 2 (`invdetails <id>`, one at a time).

- **`invdetails <id>` works on a keyring item** (fixture 02, key 3992813839: `Key`, flag `onkeyring`, timer as text). The opening tag `{invdetails}` carries no id; the deep scan checks the header's id against the item it asked for.
- The opening tag can follow a prompt on the same line (`[...] > {invdetails}`, fixture 02).

`{invheader}` split on `|` keeping empty fields. **14 fields in every capture**, one more reserved field than `help invdetails` lists:

| # | Field | Notes |
|---|---|---|
| 1 | object id | |
| 2 | level | |
| 3 | type name | `Potion`, `Food`, `Container`, `Key`, `Treasure`, `Trash`, `Armor` |
| 4 | value | gold; the bag is 2000, the training boots 0 |
| 5 | weight | |
| 6 | wear location | `legs`, `feet`, `hold`, ...; empty when not wearable |
| 7 | flags | `", "` separated words: hum, glow, magic, nosell, burn-proof, v3, searchable, anti-evil, unique, held, nolocate, solidified, resonated, illuminated, nosteal, noreown, staticchecked, luasec, auctioned, onkeyring |
| 8 | owner | `Redmond` on the treasure token; empty otherwise |
| 9 | fromclan | `The Wolf Administration` on the token |
| 10 | timer | text: `Expires in 7 days and 14:08:31` (converted to seconds when it matches; else kept as `timerText` only) |
| 11 | reserved1 | `2` on the suit armor, `1` on the training boots, empty elsewhere. Meaning unknown: kept, ignored |
| 12-13 | reserved | always empty |
| 14 | score | from the user's `compare set` weights (str10 int10 wis15 dex10 con15 luck10 hr5 dr5 dam4) |

Tags after the header:

- `{statmod}<stat name>|<value>`: collected in order (`statmods`) and summed by name (`stats`). Names seen: Intelligence, Mana, Constitution, Hit points, Moves, Hit roll, Strength.
- `{spells}a|b|c|d|e|f|g`: seven integers, kept raw (`spells.raw`). See Unconfirmed.
- `{container}a|b|c|d|e|f|g`: seven integers, kept raw (`container.raw`). See Unconfirmed.
- `{food}N`: one number, kept raw (`food.raw`). Meaning unknown.
- Any other tag is kept as `{ tag, body }` in `other`, never an error. Keys, trash, treasure and armor without stats have no tag.

### The invdetails cache (Session 2)

Not a game format: `<profile>/aard-invclean-data/cache.lua`, written by `invclean.cache`.

```lua
-- aard-invclean invdetails cache. Safe to delete.
return {
  ["entries"] = {
    ["4001833296"] = {
      ["details"] = { ["id"] = 4001833296, ["level"] = 22, ["typeName"] = "Armor", ["value"] = 22,
        ["wearloc"] = "legs", ["flags"] = { "magic", "anti-evil", "v3" }, ["score"] = 10, ... },
      ["fetched"] = 1765200000, ["level"] = 22, ["name"] = "a businesslike skirt", ["type"] = 7,
    },
  },
  ["saved"] = 1765200000,
  ["version"] = 1,
}
```

- Keyed by object id as a string (`%.0f`; ids exceed 2^31). Each entry keeps the parsed invdetails fields (no raw lines) plus the **name, level and type of the `invdata` row** it was fetched for. If a later row for the same id differs in any of the three, the entry is ignored and the item is fetched again.
- Loaded in an empty environment. A missing file is an empty cache; a corrupt, hostile or wrong-shaped file is ignored with a one-line warning (the next save rewrites it). Bad entries are dropped one by one.
- Saved after every deep scan, also a stopped or timed-out one, so a rerun continues. `invclean cache clear` empties it and deletes the file.

## Object ids and the by-id commands (Session 3)

From `help objectid` (quoted by the user, not captured in `fixtures/`): "Every object manipulation command in Aardwolf can use this id instead of the object name." Ids are exact: they cannot be shortened, and `all.<id>` / `2.<id>` do **not** work.

So every action targets one item by its full id, the decimal form of the `invdata` row's first field (`%.0f`; ids exceed 2^31):

| Command | Sent for |
|---|---|
| `sell <id>` | sell one item |
| `keep <id>` | keep one item |
| `drop <id>` | first half of a disposal |
| `sacrifice <id>` | second half, only right after "You drop <name>." for the same id |

`<id>` matches `^%d+$`. `invclean.actions.build` is the only code that makes these strings. Never keywords, never `all`.

**Confirmed in the game (fixtures 10, 11, 13):** all four work by object id and reply with the same texts as the name forms: `Keep status added to Some Bellybutton lint.` plus the NOTE; `You sell Some Bellybutton lint to Master Weaponsmith Xena for 50 gold.`; `You drop a bright orange suit.`; `The Foundation gives you 3 gold coins for a bright orange suit.` Each reply started on the previous prompt's line.

**Still ASSUMED, never observed:**
- the reply to a refused `sell <id>` (assumed to be the name form's `<keeper> is not interested in <name>.`, fixture 07);
- the reply when selling outside a shop (unknown; any text the package does not recognize stops the run, so `invclean clean` outside a shop stops at the first item with nothing further sent).

Every reply that does not match is treated as an error (the queue stops, the lines go to `unknown-replies.txt`), so a different text stops the package instead of being misread.

### Replies the executor accepts

The lines after the command up to the next prompt (blank lines ignored; the reply may start on the previous prompt's line, as in fixture 07). Exactly one of these, naming the item (clean name) with no `N *` count, and nothing else:

| Command | Accepted | Outcome |
|---|---|---|
| `sell <id>` | `You sell <name> to <keeper> for N gold.` | sold, N gold |
| `sell <id>` | `<keeper> is not interested in <name>.` | refused: remembered in `marks.lua` (kind "refused"), shown as REFUSED |
| `keep <id>` | `Keep status added to <name>.` plus the two `**NOTE: ... keepflag ...` lines (fixture 06) | kept |
| `drop <id>` | `You drop <name>.` | dropped: the sacrifice is sent at once, without waiting for the prompt |
| `sacrifice <id>` | `<god> is not impressed with <name>.` | disposed |
| `sacrifice <id>` | `<god> gives you N gold coins for <name>.` (fixtures 12, 13; `coin` for 1 is assumed) | disposed, N gold |
| `sacrifice <id>` | `<name> crumbles into dust.` (fixture 12: printed after `You drop`, so it lands in the sacrifice's reply) | disposed: the drop destroyed it |

Anything else: unknown. Includes error texts (`You can't do that here.`, `You don't see that here.`, `You do not have that item.` seen for `drop` by name in fixture 12), another item's name, a stack (`2 * name`), any extra line (channel or market messages arriving inside a reply also count), and the rewarded-sacrifice message, which has never been captured.

### Files written by the actions (not game formats)

- `actions.log`: `[YYYY-MM-DD HH:MM:SS] KIND text`, KIND one of `FLOW` (a batch or click starts), `SEND`, `RECV` (each line while waiting for a reply), `SKIP` (failed the check right before sending), `REFUSED` (a string the gate refused), `TIMEOUT`, `STOP`, `BEGIN`/`END`, `RESULT` (the summary), `VERIFY`, `INVALID`. Renamed to `actions.log.1` past 200 KB.
- `unknown-replies.txt`: `=== <time>  after: <command>  (<reason>)` followed by the raw reply lines.
- `marks.lua` (0.4.0; replaces 0.3.0's `refused.lua`, which is no longer read):

```lua
-- aard-invclean marks (dispose marks and shop refusals). Edit with `invclean mark/unmark`.
return {
  ["entries"] = {
    ["4001805058"] = { ["kind"] = "dispose", ["reason"] = "user", ["name"] = "a bright orange suit",
      ["level"] = 7, ["type"] = 7, ["time"] = 1765200000 },
    ["4001790719"] = { ["kind"] = "refused", ["reason"] = "refused by Master Weaponsmith Xena",
      ["keeper"] = "Master Weaponsmith Xena", ["name"] = "Some Bellybutton lint", ["level"] = 24,
      ["type"] = 7, ["time"] = 1765200000 },
  },
  ["version"] = 1,
}
```

  Keyed by object id as a string. `kind` "dispose" (reason "user", "refused by <keeper>", or automatic "nosell", "value 0", "rule") or "refused". Read in an empty environment; a corrupt file is ignored with one warning; bad entries are dropped one by one.

## Messages

Seen but never parsed (the package never sends `unkeep`): `Keep status removed from Some Bellybutton lint.` (fixture 10).

| Message | Function | Result |
|---|---|---|
| `The Foundation gives you 6 gold coins for a bright orange suit.` | `sacrificed` | god, gold, name (fixtures 12, 13) |
| `Some Bellybutton lint crumbles into dust.` | `crumbled` | name (fixture 12) |

Parser: `invclean.messages` (one function per message; `parse(line)` tries them all). A leading prompt is ignored. Acted on since Session 3 through `invclean.actions.judge` (above).

| Message | Function | Result |
|---|---|---|
| `Keep status added to Vladia's Shopping Bag.` / `Keep status added to 2 * Master of Riddles.` | `keepAdded` | count, name |
| `You sell a bright red ball to Master Weaponsmith Xena for 1 gold.` / `You sell 3 * a businesslike skirt to ... for 28 gold.` | `sold` | count, name, keeper, gold |
| `Master Weaponsmith Xena tells you 'I would pay around 11 gold coins for a businesslike skirt.'` (`coin` when 1) | `valueQuote` | keeper, gold, name |
| `Master Weaponsmith Xena is not interested in Aylorian Academy training boots.` | `notInterested` | keeper, name |
| `You drop Aylorian Academy training boots.` | `dropped` | count, name |
| `The Foundation is not impressed with Aylorian Academy training boots.` | `notImpressed` | god (varies per character), name |

- `sold` matches the name up to the **last** ` to `, so an item called "a key to the city" survives; a shopkeeper whose name contains " to " would not.
- `sell all` stacks by name across levels (`3 * a businesslike skirt` for levels 22, 22 and 19) and prints **nothing** for items it skips (the nosell boots were left silently).
- `keep` prints a `**NOTE: This is NOT the same as a 'keepflag'...` paragraph after single keeps.

## `showskill <n>`

```
      Levels for Cure critical (Sn: 24)   (Nofail Spell)
         Levels for Fly (Sn: 48)   (Spell)
```

Parser: `invclean.showskill` → `{ sn, name }`. Seen: 24 Cure critical, 48 Fly. 90 = Black Lotus comes from the `potsearch` help (per the fixture notes), not from a `showskill` capture.

## `inv filter <arg>` (and `inv`, `keyring list`, `look in <bag>`)

```
( 2) (K) (Hum) Academy Healing Potion (1)
     (Glow) (Hum) Vladia's Shopping Bag (1)
( 6) ** Items on Keyring **
No items found with those filter options.
That is not a valid inventory filter argument. See 'help ifilter'.
```

Parser: `invclean.invfilter` → `{ status = "ok"|"empty"|"error", rows, keyring, error }`.

- Row: `( N) ` (count) or five spaces (count 1), then prefixes, the name, and ` (level)`.
- Prefixes removed into `tags`: `(K)`, `(Glow)`, `(Hum)`, `(Nolocate)` (seen), `(Invis)`, `(Magic)` (assumed). Other parenthesised text is part of the name: `(!(Griffon's Blood)!)`.
- Every filter output ends with `( N) ** Items on Keyring **`, even when nothing matches; it is not a row (`keyring = N`).
- `No items found with those filter options.` → status `empty`. `That is not a valid inventory filter argument...` → status `error` (seen for `inv filter timers`, although `help ifilter` lists it).

## Unconfirmed

- **`{spells}` reading (TENTATIVE):** `1|20|24|24|24|0|0` read as: field 1 unexplained (always 1), field 2 spell level, fields 3-7 spell numbers with 0 = empty. Fits: healing potion level 20 casting 24 (Cure critical) ×3, black lotus level 10 casting 90 ×3, Griffon's Blood level 1 casting 48 (Fly). The code stores `raw` plus `level`/`spellNumbers` with `tentative = true`.
- **`{container}` reading (INFERRED):** `300|20|14|6|12|7|80` named capacity, heaviestItem, holding, itemsInside, totalWeight, burden, weightPercent. Only `itemsInside = 6` is confirmed (the bag holds 6 items). Stored as `raw` plus the names, `inferred = true`.
- `{food}90`: meaning unknown.
- `{invheader}` field 11 (`reserved1`): meaning unknown.
- Pills (type 19), wands, staves, scrolls: not captured; their `invdetails` tags are unknown (they will land in `other`).
- Containers inside containers: not seen. The scan reads only containers found at the top level.
- Whether `(Invis)` / `(Magic)` prefixes appear in `inv` lists, and in what order.
- `destroy` and disposal of owned items: not captured. (`destroy` stays manual.)
- What the game sends after a crumble for the already-sent `sacrifice <id>` (probably an error such as "You don't see that here."; not captured). It arrives after the step is judged and is not checked; if it came later than `actionDelayMs` it would land in the next command's reply and stop the queue (safe).
- The by-id `drop <id>` and `sacrifice <id>`, and the by-id sell refusal (see "Object ids"). `keep <id>` and `sell <id>` are confirmed (fixtures 10, 11).
- What `sell <id>` replies outside a shop, what a refused `sell <id>` replies, and what `keep <id>` replies for an item already kept.
- Whether a shop's "not interested" depends on the shop (item type it trades in) rather than the item. Since 0.4.0 a refusal only annotates (REFUSED) and `clean` offers the item again at the next shop.
- Whether items inside bags are protected from `sell all` / `drop all`: unknown.
