# aard-invclean fixtures

Raw captures from the user's Aardwolf session (level 28 Human Ranger/Shaman).
They are pasted exactly as received, so they include the command echoes the
user typed, prompt lines, and unrelated game output. Parsers must tolerate all
of that. Do not "clean up" these files; add cleaned copies next to them if a
test needs one.

## File map

| File | Contains |
|---|---|
| 00_help_and_early_samples.txt | `help autokeep`, `help typetags` (an empty placeholder), `help invdata` (the official field list), an empty `inv filter looted`, `look in bag`, the `keyring` usage line |
| 01_batch_listing.txt | One batch of 9 commands run back to back: `invdata` (12 items), `keyring list`, `keyring data` (6 keys), `inv filter potion / pill / food / key / container / timers`. Outputs are interleaved with prompt lines. `inv filter timers` is rejected. |
| 02_batch_details.txt | `invdata <bag id>` (6 items), then `invdetails` for: healing potion, black lotus potion, Griffon's Blood potion, food, container (the bag), a keyring key, a treasure token |
| 03_showskill.txt | `showskill 24` (Cure critical) and `showskill 48` (Fly) |
| 04_post_hunt_listing.txt | `invdata` after a hunt (28 items: 16 loot + 12 old) and `inv filter looted` |
| 05_loot_invdetails.txt | `invdetails` for six loot items (Trash, and five Armor pieces with `{statmod}` lines) |
| 06_keep_sell_session.txt | `keep` commands, `inv` with `(K)` marks, a wear message, `keep all.potion`, walking to a shop, `value`, then `sell all`. The user's `eqcheck` output is NOT in this file. Market spam and a broadcast line (`>>> ... has reincarnated ... <<<`) appear mid-output. |
| 07_unkept_and_boots_refusal.txt | `inv filter unkept`, `sell boots` (refused), `invdata` (13 items, now with K flags) |
| 08_boots_disposal.txt | `invdetails` of an unsellable item (`nosell`), `drop`, `sacrifice` ("not impressed") |
| 09_boots_gone.txt | `look` and `inv filter unkept` afterwards: the sacrificed item is gone |
| 10_keep_by_id_and_unkeep.txt | 0.3.0 in Mudlet: `invclean plan` with links, a `[keep]` click (the package sent `keep 4001790719`), `inv` with the `(K)`, then a manual `unkeep lint` ("Keep status removed from ...") |
| 12_manual_drop_crumble_and_rewarded_sac.txt | By hand: `drop lint` ("You drop ..." then "Some Bellybutton lint crumbles into dust."), a second `drop lint` ("You do not have that item."), `inv`, `drop suit`, `sac suit` rewarded: "The Foundation gives you 6 gold coins for a bright orange suit." |
| 13_dispose_by_id_rewarded.txt | 0.3.0: plan with a `disposeNames` rule, `invclean dispose`, confirm: `drop 4001805058` then `sacrifice 4001805058`, rewarded ("... gives you 3 gold coins for ..."), which 0.3.0 did not know yet, so it stopped and warned; `look` shows the suit gone |
| 11_sell_by_id.txt | 0.3.0 at Xena's: `invclean plan`, a `[sell]` click (the package sent `sell 4001790719`): "You sell Some Bellybutton lint to Master Weaponsmith Xena for 50 gold." |
| 15_eqcheck_example.txt | aard-inveq's `eqcheck` report from a real run (pasted by the user): no upgrades, medal2-4 nothing fits, three long swords (4002259091; 4001808540, 4002362004) for the empty `second` slot, `above` not checked. The 0.4.0 `clean` sold those swords; 0.5.0's GEAR-CANDIDATE tests are built from it |
| 14_clean_batch_sell.txt | 0.4.0 at Xena's: `invclean clean` (the confirmation screen: 7 GEAR + 1 REVIEW), a market INFO line while it waited, `[confirm]`, eight `sell <id>` replies (the first on the prompt's line), the summary (95 gold) and `verified` |

## Counts to test against

- 01 `{invdata}`: 12 rows. 01 `{keyring}`: 6 rows.
- 02 `{invdata 3887193971}`: 6 rows.
- 04 `{invdata}`: 28 rows.
- 07 `{invdata}`: 13 rows.

## Format quirks

- **invdata / keyring row:** `objectid,flags,itemname,level,type,unique,wear-loc,timer`.
  The name is free text and could contain commas. Parse the first two fields
  from the left and the last five from the right.
- **Block tags:** `{invdata}`, `{invdata <containerid>}`, `{keyring}`, each closed by `{/invdata}` / `{/keyring}`.
  The closing tag does not carry the container id. An opening tag can follow a
  prompt on the same line (`[...hp...] > {keyring}`).
- **Names carry Aardwolf color codes:** `@w`, `@C`, `@x226` (three-digit xterm codes) etc.
  The `invdata` flag letters do NOT include sellability, ownership or `nosell`.
- **Stacked items are separate rows.** `inv` shows `( 2) name (level)` but
  `invdata` gives one row per object id. Items stack by name, even across
  levels, when sold (`sell all` printed `3 * a businesslike skirt` for levels 22, 22 and 19).
- **Keys are not in `invdata`.** They are read with `keyring data`. The last
  field is seconds until expiry. `invdetails` works on a keyring item by id and
  shows the timer as text (`Expires in 7 days and 14:08:31`) plus the flag `onkeyring`.
- **Every `inv filter ...` appends** `( 6) ** Items on Keyring **`, even when
  nothing matches. When nothing matches it also prints `No items found with those filter options.`
- **`inv filter timers`** is rejected with `That is not a valid inventory filter argument. See 'help ifilter'.`
  although `help ifilter` lists it.
- **invdetails header** (split on `|`, keeping empty fields):
  1 id, 2 level, 3 type name, 4 value, 5 weight, 6 wearloc, 7 flags
  (comma+space separated), 8 owner, 9 fromclan, 10 timer (text),
  11-13 reserved, 14 score. This is one more reserved field than the game's
  `help invdetails` says. Field 11 was `2` on the suit armor, `1` on the training boots,
  empty elsewhere. Meaning unknown; ignore it.
- **Item score** (field 14) uses the user's `compare set` weights
  (str10 int10 wis15 dex10 con15 luck10 hr5 dr5 dam4; hp, mana, moves and resists are 0).
- **Type tags after the header:**
  - `{statmod}<full stat name>|<value>` (Intelligence, Mana, Hit points, Constitution, Moves, Hit roll, Strength, ...)
  - `{spells}1|<level>|<spell1>|<spell2>|<spell3>|<spell4>|<spell5>`: this reading is a guess. Spell numbers 24 = Cure critical,
    48 = Fly, 90 = Black Lotus (confirmed by `showskill` and the `potsearch` help). The leading `1` is unexplained.
  - `{food}90`: meaning of 90 unknown.
  - `{container}300|20|14|6|12|7|80`: fits capacity, heaviest item, holding, items inside (6),
    total weight, item burden (6+1), weight multiplier percent. Inferred.
  - Keys, trash and treasure have no type tag. Pills have not been seen yet.
  - Unknown tags must be kept raw and never cause an error.
- **Flags seen in invdetails:** hum, glow, magic, nosell, burn-proof, v3, searchable, hold (that is a wearloc),
  anti-evil, unique, held, nolocate, solidified, resonated, illuminated, nosteal, noreown, staticchecked, luasec, auctioned, onkeyring.
  `owner` is filled for owned items (token: owner `Redmond`, fromclan `The Wolf Administration`).
- **Messages:**
  - `Keep status added to <name>.` / `Keep status added to 2 * <name>.`
  - `You sell <name> to <keeper> for N gold.` / `You sell N * <name> to <keeper> for N gold.`
  - `<keeper> tells you 'I would pay around N gold coin(s) for <name>.'`
  - `<keeper> is not interested in <name>.` (a single `sell` of an unsellable item)
  - `You drop <name>.`
  - `<god> is not impressed with <name>.` The god's name varies per character ("The Foundation" here).
    Rewarded: `<god> gives you N gold coins for <name>.` (fixtures 12, 13).
  - `<name> crumbles into dust.` right after `You drop <name>.` for some items (fixture 12).
  - `sell all` prints nothing for items it skips (the training boots were silently left behind).
    The way to find leftovers is to re-read the inventory afterwards.
- **Prompt lines** look like `[833/833hp 609/609mn 957/957mv 0qt 954tnl] > ` and the next
  output can start on the same line after the `> `.
- **By id (fixtures 10, 11, 13):** `keep <id>`, `sell <id>`, `drop <id>` and `sacrifice <id>` reply exactly like the name forms; the reply can start on the previous prompt's line.
- **Not covered:** pills, wands/staves/scrolls, `eqcheck` output,
  `destroy`, owned-item disposal, items inside bags other than the Academy ones.
