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
- `flags` is a string of letters (`H`, `GH`, `NIH`, `KGH`, `NK`, `NGH`), or empty. **Unknown:** what each letter means.
- `type` is a number. Seen: 1 (a light item), 3 (wand), 4 (staff/rod), 5 (weapon), 6 (treasure), 7 (armor), 8 (potion), 11 (container), 13 (key, shovel), 14 (food/drink), 15 (boat), 20 (a "magic school bus"). These pairings come from the item names only. **Unknown:** the official type table.
- `unique` is 0 or 1.
- `wearloc` is the slot number from `wearable`, or -1 when not worn. Worn items can use numbers outside the wearable table (33, a quiver). Those are ignored for slot mapping.
- `timer` is -1 for none, otherwise a number (keys: 1207811, 1035552). **Unknown:** its unit.

## `compare <slot> [wearable]`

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
- A slot name in the first column (`Neck1`, `Neck2`) means the candidate is already worn in the paired slot. **Unknown:** the text used for other paired slots (ears, wrists, fingers, medals, wielded/second). The parser lowercases whatever is there.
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
