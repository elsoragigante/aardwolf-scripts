# aard-invclean

A Mudlet (Lua) package for Aardwolf that helps clean up the inventory after a hunt. Version 0.5.0.

## The workflow it is built for

1. Hunt.
2. In town, review and upgrade gear with aard-inveq (`eqcheck`). Since 0.5.0, if aard-inveq is installed, `invclean plan` and `invclean clean` also ask it directly which carried items are upgrades or fit an empty slot, and `clean` leaves those alone (GEAR-CANDIDATE).
3. Look through the rest of the loot and flag useful things as keep (`invclean plan`, the `[keep]` links).
4. Go to a shop and try to sell everything eligible (`invclean clean`).
5. Look at the list of items that THIS shop refused but that look sellable elsewhere (REFUSED).
6. For each, either mark it for disposal (`[mark for disposal]`) or leave it to try at another vendor next time.
7. Eventually only items marked for disposal are left: run ONE bulk dispose (`invclean dispose`).

Every game command is sent one item at a time with the item's full object id: `sell <id>`, `keep <id>`, `drop <id>`, `sacrifice <id>`. Nothing is sent until you click a link or type a command; lists of more than one item ask for confirmation; everything is checked again against a fresh `invdata` first; any reply the package does not recognize stops it at once. `invclean clean` only ever sells. Marking only writes a local file. Owned items (`destroy`) are never touched.

**Checked in Mudlet:** `keep <id>`, `sell <id>`, `drop <id>` + `sacrifice <id>` (0.3.0, fixtures 10-13). `invclean plan` and an 8-item `invclean clean` (0.4.0, fixture 14). **Not yet run in Mudlet:** a refusal, marks, bulk dispose, stop, and all of 0.5.0 (the aard-inveq hook); see `docs/mudlet.md`.

## Commands (in Mudlet)

| Command | What it does |
|---|---|
| `invclean plan` | Read-only overview with links (below). `invclean plan all` expands CONSUMABLE, PROTECTED, KEPT. Asks aard-inveq first when it is installed |
| `invclean clean` | Asks aard-inveq first (when installed), then lists everything this shop could buy: SELL and REFUSED, plus GEAR and REVIEW (settings `cleanGear`, `cleanReview`), grouped, with level, id, list value. GEAR-CANDIDATE items (inveq's upgrades and empty-slot candidates) are left out and listed under "Excluded (inveq says these may be upgrades)"; without aard-inveq a prominent reminder to run eqcheck appears when gear is included. `[confirm]` sends one `sell <id>` per item. Never drops or sacrifices. What the shop refuses is remembered (REFUSED) and listed afterwards |
| `invclean mark <id>` / `invclean unmark <id>` | Mark one item for disposal / remove a mark you set. Sends nothing |
| `invclean dispose` | Lists every item marked for disposal, with the reason; `[confirm]` drops and sacrifices each (cannot be undone). Works anywhere |
| `invclean keep <id>` | Keep one item by object id (also removes its disposal mark) |
| `invclean confirm` / `invclean cancel` | Go ahead with / forget the list on screen. Lists expire after 60 s and are cancelled if a fresh scan shows any of their items changed |
| `invclean marks` / `invclean marks clear` | What is marked and why (counts per reason) / delete all marks (asks for `invclean marks clear confirm`) |
| `invclean stop` | Stop a scan or the running actions at once (nothing more is sent), cancel a pending list, stop waiting for aard-inveq |
| `invclean log` | Path of `actions.log` and its last 20 lines |
| `invclean` | The inventory report (read-only) |
| `invclean deep` | Read `invdetails` for unkept items that need it (cached) |
| `invclean rules`, `invclean cache [clear]`, `invclean debug on/off`, `invclean help` | Rules file, details cache, raw output, the command list |

`invclean sell` only says "use invclean clean".

### The plan

Example (constructed inventory, level 20; `[...]` are links):

```
invclean plan (read-only)
[clean up: sell everything eligible]  [dispose marked (3)]
The loop: [keep] what you want, clean up at a shop (sells only), mark what shops refuse, then dispose of the marked items in one go.
SELL (1)
  a bright red ball  lvl 3  list value 3  (sellTypes Trash) [keep] [mark for disposal]
GEAR (compare with eqcheck first) (1)
  a businesslike skirt  legs  lvl 22  score 10  (above your level) [keep] [mark for disposal]
REVIEW (0)
REFUSED (a shop was not interested; another may buy) (1) [mark all 1 for disposal]
  a silver ring  refused by Xena, 2 h ago [keep] [mark for disposal]
UNKNOWN (no details yet) (1)
  suit pants  (no details) [keep]
MARKED FOR DISPOSAL (3)
  a businesslike skirt  (user) [unmark] [keep]
  Aylorian Academy training boots  (nosell) [keep]
  a mystery box  (value 0) [keep]
OWNED (needs destroy, by hand only) (1)
  a gilded helm  owner Someone
CONSUMABLE (1): Academy Healing Potion
PROTECTED (4): Vladia's Shopping Bag, a rare gem, a held orb, ...
KEPT (1): Daily Blessing Reset Token
...
```

- The two top links and `[mark all N for disposal]` only open a confirmation screen. A per-item link acts on that ONE item after a fresh check (the click is the confirmation).
- Links appear only where the action is allowed: `[keep]` and `[mark for disposal]` on SELL, GEAR, REVIEW, REFUSED, UNKNOWN lines (no `[mark ...]` without details); `[unmark]` (your own marks only) and `[keep]` on MARKED lines; none on OWNED, PROTECTED, CONSUMABLE, KEPT.
- SELL shows `list value`, the value from `invdetails`, **not** what a shop pays.
- MARKED reasons: `user`, `refused by <keeper>` (you marked them), or automatic: `nosell`, `value 0`, `rule` (a `disposeNames` match). Automatic marks cannot be unmarked (such items can never be sold); `[keep]` them instead.
- REFUSED only annotates: `clean` offers the item again at the next shop.
- With aard-inveq installed (0.5.0), a section `GEAR - inveq upgrade / empty-slot candidates (N)` comes between SELL and GEAR, for example (fixture 15's long swords):
  ```
  [invclean] asking aard-inveq which gear is an upgrade (invclean sends nothing meanwhile)
  ...
  GEAR - inveq upgrade / empty-slot candidates (3)
    a long sword  lvl 8  score 24  fills empty second [keep] [mark for disposal]
    a long sword x2  lvl 10  score 24  fills empty second [keep] [mark for disposal]
    inveq could not check: above
  ```
  An upgrade reads `upgrade for <slot> (+<gain>)`. The last line lists slots inveq could not check (a warning only). Without aard-inveq (or when it fails or takes more than 30 s) the plan prints one line `aard-inveq not available (<reason>): gear was not checked for upgrades` and is otherwise the 0.4.0 plan.
- Items inside bags are listed but never planned or touched; keys are counted.

### What may be done to what

Checked again at execution time, so a stale or crafted link cannot bypass it:

| Action | Allowed |
|---|---|
| keep | any top-level item that is not kept and not OWNED |
| sell (`clean`) | SELL, GEAR, REVIEW, REFUSED with cached details; never nosell or value 0. GEAR-CANDIDATE only when `cleanSkipCandidates = false`; an id the confirmation screen listed as excluded never |
| mark | SELL, GEAR-CANDIDATE, GEAR, REVIEW, REFUSED with cached details |
| unmark | MARKED by you (`user`, `refused by ...`) |
| dispose | MARKED with cached details |

Never: OWNED, KEPT, items in bags; and except keep never PROTECTED, CONSUMABLE, UNKNOWN, unique, held.

Per action: a fresh scan; the item must still be at the top level with the same name, level and type; it is classified again now; then the command. Replies must be exactly the expected message for that item (sold, "not interested", keep, drop, sacrifice "not impressed" or rewarded, or "crumbles into dust" after a drop). Anything else, 3 s without a prompt, or `invclean stop` ends the run; the summary says what was done and what was not, with the raw reply. A drop whose sacrifice is not confirmed is reported as "may still be on the floor (check `look`)".

Files in `<profile>/aard-invclean-data/`: `marks.lua` (marks and refusals), `actions.log` (every command and reply line during actions; rotated at about 200 KB), `unknown-replies.txt` (unrecognized replies, to paste back), plus `rules.lua`, `cache.lua`, `config.lua`.

### The report

An excerpt (fixtures 01 and 02):

```
invclean: inventory report (read-only)
Treasure (2)
  Daily Blessing Campaign Reset Token (K) [N]
Potion (6)
  Academy Healing Potion x2 [H]
Container (1)
  Vladia's Shopping Bag [GH]  6 items inside
      Trash (3)
        a fishing permit lvl 10
Keys (6)
  7 d 14:09   a gate key lvl 5
  13 d 19:43  a small golden key
Totals: 12 carried, 2 kept, 10 unkept, 6 in containers, 6 keys
```

- Items are grouped by type (in type-number order) with a count. Items with the same name, level and flags merge into one line with `x2`, `x3`...
- `(K)` marks kept items; `[NGHMC]` shows the other flags (Nolocate, Glowing, Humming, Magical, Cursed). `lvl N` is shown when the level is not 1.
- Each container's contents are indented under it, grouped the same way.
- Keys are sorted by time left (`days d HH:MM`); keys with less than `keyWarnDays` days left are red and marked `expires soon`.
- Totals: carried counts top-level items only; kept and unkept are among those.
- During a scan (debug off), the captured rows and bare prompts are hidden; a tag that shares the prompt's line is cut and the prompt kept; lines with any other text are never touched.


### Rules file

`<profile>/aard-invclean-data/rules.lua`, created from a commented template by `invclean rules` or the first `invclean plan`, and read again by every plan:

```lua
return {
  protectNames = { "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus" },
  sellNames = { },            -- e.g. "ball", or "pat:^a smart" (Lua pattern)
  disposeNames = { },
  sellTypes = { },            -- e.g. { 10 } for Trash
  gearPolicy = "review",      -- or "sell"
  -- protectedTypes, consumableTypes, gearTypes, reviewTypes: optional overrides
}
```

Names are case-insensitive substrings of the clean name (so `"bus"` would also match "a **bus**inesslike skirt"; the template says `"school bus"`); `pat:` entries are Lua patterns. A syntax error or a wrong value prints one line and the defaults are used.

Classification, first match wins: kept, protectNames, unique / held, owner (OWNED), protected types, no details (UNKNOWN), consumable types, your disposal mark (MARKED), nosell / value 0 (MARKED, automatic), sellNames (SELL), disposeNames (MARKED "rule"), shop refusal (REFUSED), gear types (GEAR, or SELL with gearPolicy "sell"), sellTypes (SELL), else REVIEW.

### Settings

Optional file `<profile>/aard-invclean-data/config.lua`, read at install / profile load:

```lua
return { cleanGear = false, actionDelayMs = 500 }
```

| Setting | Default | Meaning |
|---|---|---|
| `cleanGear` | true | `invclean clean` also offers GEAR (run eqcheck first) |
| `cleanReview` | true | `invclean clean` also offers REVIEW items |
| `cleanSkipCandidates` | true | `invclean clean` leaves out GEAR-CANDIDATE (what aard-inveq calls an upgrade or empty-slot candidate) and lists them as excluded. false: offered like GEAR |
| `inveqTimeoutSec` | 30 | Seconds to wait for aard-inveq's answer; then the 0.4.0 behaviour |
| `gearLevelMargin` | 0 | > 0: `clean` also leaves out GEAR at most this many levels above your level (GMCP), listed under "Excluded (just above your level)". 0: off |
| `actionDelayMs` | 300 | Milliseconds between two actions (the sacrifice after its drop is never delayed) |
| `keyWarnDays` | 3 | Highlight keys with less time left than this |
| `timeout` | 5 | Seconds to wait for each scan block |
| `sendDelay` | 0.25 | Minimum seconds between scan commands |
| `promptPattern` | `^%[%d+/%d+hp .-%] >` | Lua pattern for the game prompt |
| `deepDelayMs` | 150 | Milliseconds between two `invdetails` commands |
| `deepMax` | 80 | At most this many `invdetails` per run; rerun to continue |

The 3 s reply timeout for actions is fixed. Unknown keys and wrong types are reported and ignored.

## Layout

| Path | What |
|---|---|
| `src/invclean/` | Pure Lua 5.1 modules, no Mudlet APIs |
| `mudlet/main.lua` | The Mudlet glue: one trigger, the `invclean` alias, timers, printing, the one `send()`, cleanup |
| `tools/` | `build.lua` (makes the package), `packager.lua` (used by the build and the tests; holds the version) |
| `tests/` | `run.lua`, helpers and tests |
| `fixtures/` | Raw captured game output (see `fixtures/README.md`). Never edited |
| `docs/formats.md` | Game output formats, the by-id commands and replies, and what is unconfirmed |
| `docs/mudlet.md` | Mudlet APIs used, install/uninstall, manual checklist |

## Modules

| Module | Main functions |
|---|---|
| `invclean.itemdata` | `parse(text)`, `parseLine(line, containerId)`, `parseTag(line)`, `find(parsed, kind, containerId)`, `TYPE_NAMES` |
| `invclean.invdetails` | `parse(text)`, `parseBlock`, `parseHeader`, `timerSeconds` |
| `invclean.messages` | `keepAdded`, `sold`, `valueQuote`, `notInterested`, `dropped`, `notImpressed`, `sacrificed`, `crumbled`, `parse(line)` |
| `invclean.showskill`, `invclean.invfilter` | Parsers for `showskill` and `inv filter` output |
| `invclean.capture`, `invclean.scan` | Read-only scan: `invdata`, `keyring data`, `invdata <id>`, `invdetails <id>` |
| `invclean.rules`, `invclean.classify` | The rules file; `classify(item, details, rules, { marks, candidates })` returns `{ category, reason, auto, manual, keeper, time, candidate }` |
| `invclean.gear` | The aard-inveq hook: `inveqCandidates({ api, timer, cancelTimer, timeout }, cb)` → `{ available, reason }` or `{ available, byId, count, unchecked }`; `convert`, `inveqBusy`, `unavailableLine`, `describe` |
| `invclean.cache` | The `invdetails` cache |
| `invclean.marks` | `marks.lua`: `markDispose`, `markRefused`, `remove`, `cleanup(scan)`, `syncAuto`, `summary`, `load`, `save` |
| `invclean.actions` | `build(kind, id)` (the only maker of a mutating command), `isAllowed`, `check`, `revalidate`, `autoMarks`, `judge`, `candidates` / `prepare` (clean, dispose, markall; clean's exclusions), `pendingCtx`, `checkPending`, `confirmLines` |
| `invclean.execute` | The action queue: `run(steps, check, onDone)`, `feed(line)`, `stop()`; `summary`, `verify` |
| `invclean.actionlog` | `actions.log` and `unknown-replies.txt` |
| `invclean.plan`, `invclean.report`, `invclean.screen` | The plan, the report, screen decisions |
| `invclean.colors`, `invclean.util`, `invclean.config` | Helpers and settings |

## Build and test

```bash
luajit aard-invclean/tests/run.lua
```

```bash
luajit aard-invclean/tools/build.lua
```

The build writes `aard-invclean/build/aard-invclean.mpackage` (not committed). Install it with Mudlet's Package Manager; see `docs/mudlet.md`.
