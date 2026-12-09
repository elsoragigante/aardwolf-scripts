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

## invmon_02_loot_pickup.txt

Killing a lizardman hunter with invmon on and autoloot: two items looted, then the corpse autosacrificed.

Observed facts:

- Action 4 (added to inventory) is real: for each looted item the game prints `{invitem}<row>` (name WITHOUT
  color codes) THEN `{invmon}4,<id>,-1,-1`, both BEFORE the `You get <item> from the <corpse>.` message.
- The gold line (`You get 7 gold coins from ...`) and the autosacrifice line produce no tags.
- The autosacrifice reply `The Foundation gives you 13 gold coins for the earth covered corpse of a lizardman hunter.`
  has the same shape as a rewarded sacrifice of an item (aard-invclean fixtures 12, 13): a reply parser for a
  mutating `sacrifice` must match the item NAME, not just the sentence shape.

## mudlet_01_session_a_checklist.txt

The Mudlet console (not raw game output: the package hid the tags and blocks) of aard-scripts 0.1.0 installed next to
aard-inveq and aard-invclean: `eqcheck`, `invclean plan`, `aard status`, `aard scan`, `aard invmon on/status`,
`uneq shield` / `wear shield`, `aard events`, `aard status`, `aard verify`, `aard invmon off`.

Observed facts:

- The auto-invmon notice appeared at the first prompt; eqcheck and invclean plan behaved as before, no raw tags.
- The scan left one bare prompt per read after the first: each opening tag arrives on the previous prompt's line
  (`[...] > {eqdata}`) and 0.1.0 cut only the tag. Fixed in 0.1.1 (the whole line goes while our read runs).
- `uneq` / `wear`: both tag lines hidden, both messages kept; `aard events` lists `1 removed` and `2 worn` at wear-loc 23.
- This character's item name really contains brackets: `[[a make-shift shield]]`.
- `aard verify` right after: no drift. GMCP level 34 was read at install (generation 1, gear generation 1).

## invmon_03_unverified_drop_sell_eat_quaff.txt

aard-scripts 0.3.0's own `<profile>/aard-scripts-data/unverified-events.log`, copied unchanged (2026-12-08, Mudlet, invmon on): four samples, each the raw tag line (`>>>`) with the two lines before and after it, as the package wrote them (the `===` header lines are the package's, not the game's). No other player appears.

- `drop` (an invclean dispose): `{invmon}3,<id>,-1,-1` arrives on the prompt's line BEFORE `You drop an Aylorian Bow.`; the line before it is the hidden `{/invdata}` of invclean's verify read.
- `sell` (typed by hand): `{invmon}3` AFTER `You sell an Aylorian Bow to Master Weaponsmith Xena for 4 gold.`, on its own line.
- eating `Master of Riddles` (food): `{invmon}7` after `You eat ...` and `You are now full.`
- a healing potion (id 3887164450, an Academy Healing Potion in aard-invclean's fixture 04): `{invmon}7` after `You are already fully healed.` twice; the quaff line is outside the two-line window.

## invclean_01_dispose_with_invmon_actions_log.txt

The `actions.log` lines of the first built-in `invclean` run in Mudlet (0.3.0, same session), copied unchanged: `invclean mark <id>`, then `invclean dispose` and `[confirm]`: `SEND invdata` (the verify read), `SEND drop <id>`, the `RECV` reply lines (the prompt's line carrying `{invmon}3`, `You drop an Aylorian Bow.`), `SEND sacrifice <id>` sent at once, the reply `The Foundation gives you 1 gold coin for an Aylorian Bow.` ("coin", singular: first capture), `TIMING 1 step, 1 verify read, 0 without a read, 0.96 s` (the first real timing), RESULT, and the closing `SEND invdata`. The `RECV` lines are the game's text; the rest is the package's log format.

## Copied from the older packages

Copied unchanged (same file names and numbering) so aard-scripts never reads another package's folder.
Each family's own `fixtures/README.md` documents them.

| Copy | Original | Used for |
|---|---|---|
| `from-invclean/01_batch_listing.txt` | `aard-invclean/fixtures/01_batch_listing.txt` | `{invdata}` (12 rows), `{keyring}` (6 rows) for the seeding replay |
| `from-invclean/02_batch_details.txt` | `aard-invclean/fixtures/02_batch_details.txt` | `{invdata 3887193971}` (6 rows) |
| `from-invclean/04_post_hunt_listing.txt` | `aard-invclean/fixtures/04_post_hunt_listing.txt` | parser counts (28 rows) |
| `from-invclean/07_unkept_and_boots_refusal.txt` | `aard-invclean/fixtures/07_unkept_and_boots_refusal.txt` | parser counts (13 rows, K flags) |
| `from-invclean/*.txt` (the other 12 files, 00-15, Session C) | `aard-invclean/fixtures/` (same names) | aard-invclean's ported tests (`tests/test_ic_*.lua`): help texts, invdetails, the by-id keep/sell/drop/sacrifice sessions, the clean batch, fixture 15's eqcheck (see aard-invclean's `fixtures/README.md` for each) |
| `from-inveq/eqdata.txt` | `aard-inveq/fixtures/eqdata.txt` | `{eqdata}` (25 rows) for the seeding replay |
| `from-inveq/*.txt` (the other 22 files, Session B) | `aard-inveq/fixtures/` (same names) | aard-inveq's ported tests and the eqcheck game in `tests/eqworld.lua`: `wearable.txt`, `invdata.txt`, `invdetails.txt`, every `compare_*.txt` (see aard-inveq's `fixtures/README.md` for each) |

## Privacy rule for new captures

New fixtures (from Session C on) replace other players' names with `Player1`, `Player2`, ... (and say so in their entry here). Existing fixtures are never edited. The repository is public.

## Not yet captured

invmon actions 3 for give, 7 for pills/drinks/rotting, 9/10 (vault), 11/12 (keyring); their tests are synthetic. 0.3.0 collects samples in `aard-scripts-data/unverified-events.log` (docs/mudlet.md). Also not captured: a by-id keep with invmon on, and a full compare sweep from the debug console (planned `mudlet_02_compare_sweep.txt`).
