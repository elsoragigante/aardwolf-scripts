# Aardwolf output formats

Each format below was read from the captures in `fixtures/` (one character, Mudlet console). Anything marked **unknown** is not yet determined. Don't guess at it: capture more output first.

## Color codes

Item names in `eqdata` and `invdata` contain color codes. `inveq.colors.strip` removes them:

| Code | Meaning | Example |
|---|---|---|
| `@x` + 1-3 digits | xterm 256 color | `@x48`, `@x226`, `@x040` (leading zero seen) |
| `@` + letter | basic color | `@W`, `@w`, `@R`, `@Y`, `@C` |
| `@@` | a literal `@` | (not seen in captures; handled anyway) |

An `@` followed by anything else is kept. The compare tables are already plain text.

## `wearable`

```
Num Keyword       Description                     Wear Flag
--- ------------  -----------------------------  ----------
  0        light  [ Used as light       ]:            light
  5        neck1  [ Worn around neck    ]:             neck
 20      rfinger  [ Worn on right finger]:           finger
 25       second  [ Off-Hand Weapon     ]:            wield
```

- Columns: slot number, slot keyword, `[ description ]:`, wear flag.
- Slots 0-27, 30 and 32 exist. 28, 29, 31 and 33 are absent.
- Wear flags shared by several slots: `ear` (lear, rear), `neck` (neck1, neck2), `medal` (medal1-4), `wrist` (lwrist, rwrist), `finger` (lfinger, rfinger), `wield` (wielded, second).

## `eqdata` / `invdata`

```
{eqdata}
3941777200,H,@Ga tangleweed breastplate@w,1,7,1,12,-1
3984167104,NIH,@x48Neophyte's @x226Insight Crystals@w,1,7,1,2,-1
{/eqdata}
{invdata}
4000542719,,a small golden key,1,13,0,-1,1207811
{/invdata}
```

Fields: `objectid,flags,name,level,type,unique,wearloc,timer`.

- Names may contain commas. Take the first 2 and last 5 fields by position; whatever lies between them is the name. No real name with a comma was captured, so the tests use a synthetic line.
- `flags` is a string of letters (`H`, `GH`, `NIH`, `KGH`, `NK`, `NGH`), or empty. From the game's `help invdata`:

  | Letter | Meaning |
  |---|---|
  | `N` | Nolocate |
  | `I` | Invis |
  | `K` | Kept |
  | `G` | Glowing |
  | `M` | Magical |
  | `C` | Cursed (nodrop/noremove) |
  | `H` | Humming |
  | `E` | Envenomed (temporary) |
  | `T` | Tempered (temporary) |
  | `W` | Weakened (temporary) |
- `type` is a number. The table from `help invdata`:

  | # | Type | # | Type | # | Type |
  |---|---|---|---|---|---|
  | 1 | Light | 10 | Trash | 19 | Pill |
  | 2 | Scroll | 11 | Container | 20 | Portal |
  | 3 | Wand | 12 | Drink Container | 21 | Beacon |
  | 4 | Stave | 13 | Key | 22 | Gift Card |
  | 5 | Weapon | 14 | Food | 23 | Unused |
  | 6 | Treasure | 15 | Boat | 24 | Raw Material |
  | 7 | Armor | 16 | Mob Corpse | 25 | Campfire |
  | 8 | Potion | 17 | Player Corpse | 26 | Forge |
  | 9 | Furniture | 18 | Fountain | 27 | Runestone |
- `unique` is 1 (unique) or 0.
- `wearloc` is the slot number from `wearable`, or -1 when not worn. Worn items can use numbers outside the wearable table (33, a quiver). Those are ignored for slot mapping.
- `timer` is seconds until the item disintegrates, or -1 for none (keys: 1207811 s, about 14 days).

## `compare <slot> [wearable]`

The `compare_sweep` capture noted in Session 1 was 8 commands, `compare <slot> wearable` for head, torso, body, waist, arms, legs, feet and second. They are split into the `compare_*_wearable.txt` fixtures.

```
Comparing worn 'Neophyte's Glyph-woven Shirt' to worn/inventory items:

Wear Location   Lvl Item Description               Object Id    Score
--------------- --- ------------------------------ ---------- -------
** This Item **   1 Neophyte's Glyph-woven Shirt   3941932836      10
--------------- --- ------------------------------ ---------- -------
                 17 a constable badge              4000199195      35
Neck2            24 (Polished) The Amulet of Rolac 3999840769      25

[ 8 items listed ]
See 'compare <item> details' for detailed stats on a single item.
```

- Fixed widths: wear location 15, level 3, name 30, object id 10, score 7, separated by one space. The parser reads the first column's width from the dash line.
- Names are cut off at 30 characters. The header's quoted name has apostrophes, so the parser ignores it.
- `** This Item **` marks the worn item. Rows after it are candidates.
- In a slot compare, a slot keyword in the first column, capitalized, means the candidate is the item worn in the paired slot (same wear flag): `Neck1`/`Neck2`, `Rear` (from `compare lear`), `Rwrist`, `Rfinger`. The parser lowercases it, which gives the slot keyword (`rear`). Such rows are not carried items, so the analysis skips them. **Unknown:** the label for medals (only one medal was worn when `compare medal1 wearable` was captured; presumably `Medal2` and so on) and for `wielded`/`second`.
- With `wearable`, the game hides items you can't wear yet (level 29 rows vanish from the neck list). The anti-good headpiece is still listed.
- The list is sorted by score, highest first.

Block endings:

| Ending | Status |
|---|---|
| `[ N items listed ]` (then a "See 'compare ..." line) | `ok` |
| `No matching items found.` (no "items listed" line) | `none`; the worn row is still present |
| `You have nothing worn on your <text>.` | `empty`; no table at all |

The "nothing worn" message can share a line with the previous prompt:

```
[833/833hp 609/609mn 957/957mv 0qt 954tnl] > You have nothing worn on your dual wielded.
```

The `<text>` is a description, not the slot keyword (`second` reads "dual wielded").

The prompt line `[833/833hp 609/609mn 957/957mv 0qt 954tnl] >` can appear before, after, or between blocks.

## `compare <slot> wearable containers`

**Unknown.** The `containers` argument (items inside carried bags) has not been captured. `includeBags` waits for `fixtures/compare_body_containers.txt` (record it with `inveq record compare body wearable containers`).

## `compare set all`

```
                          Default   Your
Affect Bonus      Keyword Points    Points
----------------- ------- -------  -------
Strength          str          10       10
Hit points        hp            0        0
Damage            dam           4        4
------------------------------------------
```

These are the score weights. Not parsed yet. With HP, mana and resists weighted 0, many items score 0.

## `invdetails <id>`

```
{invdetails}
{invheader}3941777200|1|Armor|500|5|torso|unique, hum, magic, v3||||1|||70
{statmod}Hit roll|1
{/invdetails}
{invdetails}
{invheader}4000257236|24|Weapon|24|3|wield|glow, anti-good, v3|||||||122
{weapon}sword|28|slash|Slash|
{statmod}Damage roll|1
{/invdetails}
{invdetails}
{invheader}3887193971|1|Container|2000|1||glow, hum, magic, burn-proof, v3|||||||0
{container}300|20|9|5|8|6|80
{/invdetails}
```

`{invheader}` fields by position (pipe-separated, empties kept):

| # | Field | Notes |
|---|---|---|
| 1 | objectid | |
| 2 | level | |
| 3 | type | text: Armor, Weapon, Treasure, Container |
| 4 | value | |
| 5 | weight | |
| 6 | wearloc | wear flag name (`torso`, `head`, `neck`, `wield`); blank if not wearable |
| 7 | flags | comma-and-space list: `glow, anti-good, v3` |
| 8 | owner | blank in all captures |
| 9 | clan | blank in all captures |
| 10 | timer | blank in all captures |
| 11 | unknown | `1` and `2` seen, otherwise blank. Ignored |
| 12-13 | unknown | blank in all captures |
| 14 | score | same score `compare` shows (70, 122) |

- `{statmod}Name|value`: one stat per line, for example `Hit roll|1` and `Mana|20`.
- `{weapon}sword|28|slash|Slash|`: weapon type, average damage, damage type, then `Slash` and an empty trailing field. **Unknown:** field 4 (the capitalized damage word?) and field 5. The parser keeps them in `weapon.raw`.
- `{container}300|20|9|5|8|6|80`: kept raw. **Unknown:** what the fields mean.

## `compare <item id> [wearable]` (item mode)

Recorded with `inveq record` (`fixtures/compare_item_blade.txt`, `fixtures/compare_item_blade_wearable.txt`; the two are identical):

```
Comparing 'Ethereal blade' to similar worn items:

Wear Location   Lvl Item Description               Object Id    Score
--------------- --- ------------------------------ ---------- -------
** This Item **  24 an ethereal blade              4000257236     122
--------------- --- ------------------------------ ---------- -------
Wielded          20 Searing Blaze                  3997394854     150

[ 1 item listed ]
See 'compare <item> details' for detailed stats on a single item.
```

- The header reads `Comparing '<name>' to similar worn items:` (no `worn` before the name), so `inveq.compare.isStart` does not match it. Note `[ 1 item listed ]`, singular.
- `** This Item **` is the **carried** item. The other rows are only the **worn** items in matching slots, with the slot name in the first column (`Wielded`).
- Empty slots are never listed, so item mode cannot find empty slots. There is no parser for this format; nothing uses it.
