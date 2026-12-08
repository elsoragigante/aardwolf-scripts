# Fixtures: raw Aardwolf output

Real captures from one character, copied from the Mudlet console. Treat them as read-only test data. Command echoes were removed, so each file holds only what the game sent.

| File | Command | Notes |
|---|---|---|
| wearable.txt | `wearable` | Slot numbers, keywords and wear flags. No slot 28, 29, 31 or 33. |
| eqdata.txt | `eqdata` | Worn items. Color-coded names. Wear-loc 33 (a quiver) is not in the wearable table. |
| invdata.txt | `invdata` | Carried items. Keys with timers: 4000542719 (1207811), 4000542722 (1207787), 3997640074 (1035552). |
| invdetails.txt | `invdetails <id>` x5 | Ids 3941777200 (worn breastplate, score 70), 4000257235 (headpiece), 4000257236 (blade, score 122), 3999832649 (amulet), 3887193971 (bag). |
| compare_set_all.txt | `compare set all` | Score weights. Mana, resist and HP are weighted 0, so many items score 0. |
| compare_wielded.txt | `compare wielded` | Weapon slot, without `wearable`. No upgrade in the carried list. |
| compare_neck1.txt | `compare neck1` | Paired slot, without `wearable`. Row with `Neck2` in the first column = worn in the other slot. |
| compare_neck2.txt | `compare neck2` | The same, from the other slot. |
| compare_neck1_wearable.txt | `compare neck1 wearable` | Level 29 items are filtered out. 12 rows became 10. |
| compare_head_wearable.txt | `compare head wearable` | The anti-good headpiece is still listed. |
| compare_torso_wearable.txt | `compare torso wearable` | |
| compare_body_wearable.txt | `compare body wearable` | The upgrade case: carried 4000199195 scores 35, worn scores 10. |
| compare_waist_wearable.txt | `compare waist wearable` | No candidates. Ends with "No matching items found." and has no "[ N items listed ]" line. |
| compare_arms_wearable.txt | `compare arms wearable` | |
| compare_legs_wearable.txt | `compare legs wearable` | |
| compare_feet_wearable.txt | `compare feet wearable` | |
| compare_second_wearable.txt | `compare second wearable` | Empty slot. One line only, see below. |
| compare_lear_wearable.txt | `compare lear wearable` | Recorded with `inveq record`. `Rear` row = worn in the other ear. |
| compare_lwrist_wearable.txt | `compare lwrist wearable` | Recorded. `Rwrist` row. |
| compare_lfinger_wearable.txt | `compare lfinger wearable` | Recorded. `Rfinger` row. |
| compare_medal1_wearable.txt | `compare medal1 wearable` | Recorded. Only one medal worn: "No matching items found." |
| compare_item_blade.txt | `compare 4000257236` | Item mode, recorded. `** This Item **` is the carried blade; the other row is the worn `Wielded` item. Not parsed. |
| compare_item_blade_wearable.txt | `compare 4000257236 wearable` | Item mode with `wearable`. Same output. |

## Quirks the parsers must handle

- **The prompt line.** `[833/833hp 609/609mn 957/957mv 0qt 954tnl] > ` comes after each command's output. It can sit between blocks, so ignore it.
- **The empty-slot message shares the prompt's line.** compare_second_wearable.txt is the prompt followed directly by "You have nothing worn on your dual wielded." (the prompt of the previous command, then the message). Match "nothing worn" anywhere in a line, not only at the start. The slot keyword is `second`, but the message calls it "dual wielded".
- **Block end.** A compare block ends at "[ N items listed ]", at "No matching items found.", or at the "nothing worn" message.
- **Names are cut off at 30 characters** in the compare tables. Never use the name to identify an item. Use the object id.
- **The header name is unreliable.** `Comparing worn '...'` contains apostrophes (Neophyte's, Squire's). Use the `** This Item **` row instead.
- **No name with a comma exists in these captures.** Add a synthetic eqdata line to the tests for that case.
- **Color codes** in eqdata/invdata names: `@x48` and `@x226` are xterm codes, `@W`, `@w`, `@Y` and the like are single letters.

## Adding captures

In Mudlet, `inveq record <command>` saves the raw reply to `<profile>/aard-inveq-data/recordings/<timestamp>_<slug>.txt`. Copy the file here under a descriptive name and add a row to the table above. Still missing: the paired-slot label for medals (wear two medals, then `compare medal1 wearable`) and for weapons (`compare wielded wearable` while dual wielding).
