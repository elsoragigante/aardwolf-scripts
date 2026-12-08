# aard-invclean: notes for future sessions

## The user's workflow (design everything to exactly this)
1. Hunt.
2. In town, review and upgrade gear with aard-inveq (eqcheck).
3. Look through the rest of the loot and flag useful things as keep (invclean links).
4. Go to a shop, attempt to sell everything eligible (`invclean clean`).
5. Look at the list of items that THIS shop refused but that look sellable elsewhere (REFUSED).
6. For each, either mark it for disposal or leave it to try at another vendor next time.
7. Eventually only items marked for disposal are left; run ONE bulk dispose command (`invclean dispose`).

## Goal
A Mudlet package for Aardwolf that helps clean up the inventory: what to keep, sell or dispose of.
- Done (Session 1, 0.1.0): parsers for every captured format, a read-only scan (`invdata`, `keyring data`, `invdata <id>` per container) and the `invclean` report.
- Done (Session 2, 0.2.0): `invclean deep` (`invdetails <id>` for unkept items that need it, cached), the rules file, `classify()`, and `invclean plan`, a dry run.
- Done (Session 3, 0.3.0): the first mutating commands, by object id only (`sell/keep/drop/sacrifice <id>`): plan links, `invclean sell|dispose|confirm|cancel|keep <id>|log|refused`, revalidation, the executor that stops on any unexpected reply, the shop-refused list, `actions.log`.
- Done (0.4.0, the workflow rework): `marks.lua` (disposal marks with a reason, shop refusals), categories MARKED and REFUSED replacing DISPOSE, `invclean clean` (sell only), `invclean dispose` (all marked items), `mark` / `unmark` / `marks`, plan top links. In Mudlet so far: `invclean plan` and an 8-item `invclean clean` / `[confirm]` at Xena's, all sold and verified (fixture 14).
- Done (Session 4, 0.5.0): the optional hook to aard-inveq. aard-inveq 0.5.0 publishes `inveq.api.getCandidates` (its `docs/api.md`); `invclean.gear` calls it; category GEAR-CANDIDATE; `clean` leaves those items out (`cleanSkipCandidates`) and lists them as excluded; optional `gearLevelMargin`. Fixture 15 is the user's eqcheck that listed three long swords 0.4.0's `clean` then sold. Not yet run in Mudlet (checklist in `docs/mudlet.md`).
- 0.3.0 in Mudlet (fixtures 10, 11, 13): plan links, a `[keep]` click, a `[sell]` click and an `invclean dispose` / `confirm` batch all sent the right by-id commands. The dispose stopped on the then-unknown rewarded-sacrifice reply (the suit was gone); that reply is accepted now. Remaining checklist steps (batch confirm/cancel, dispose, refusal, stop, log, uninstall) are in `docs/mudlet.md`.

## Decisions from the user (keep them)
- gearPolicy "sell" with nosell armor -> DISPOSE (nosell is checked before gear). Since 0.4.0 that is MARKED "nosell" (automatic).
- sellNames on an item not yet deep-scanned -> stays UNKNOWN.
- GEAR lines collapse only when every shown field matches (Session 3 also requires the same allowed links).
- 0.4.0: a shop refusal only annotates (REFUSED); `clean` offers the item again at the next shop. There is no refusedPolicy setting.

## Boundaries
- Repository-wide conventions are in `../CLAUDE.md` (layout, prefixes, recorder first). Work only inside `aard-invclean/`.
- Self-contained: code reused from aard-inveq (colors, util, config helpers, capture, scan, screen, glue, build tool, fakemudlet) is COPIED here. Never `require` across packages.
- The one link to aard-inveq (0.5.0) is its public API, reached at call time through the `inveq` global inside `pcall` (`invclean.gear`, `inveqApi()` in the glue). Missing, wrong `api.version` (must be 1), an error or a timeout all mean "not available": one line, then 0.4.0 behaviour. Never read anything else of inveq's. The candidates come from inveq and inveq's rules decide what counts (e.g. aard-inveq 0.5.1 skips the empty `second` slot while a shield is worn or an item is held, so those weapons are no longer candidates and invclean treats them as ordinary GEAR); invclean never second-guesses the lists or interprets slot names. Session 4 touched aard-inveq for the API only; its rules are in `../aard-inveq/CLAUDE.md` and `../aard-inveq/docs/api.md`.
- `fixtures/` holds real captures. Don't edit them. To cover a case they lack, put a synthetic line in the test itself. Unknown formats (listed in `docs/formats.md` under Unconfirmed): ask the user for a capture.

## Exceptions agreed with the user
- Git for this family: work directly on `main` (no branch per session), commit as you go, push `main` when the session is done and tests pass, without asking first.

## Conventions
- Prefix `invclean` for everything Mudlet-visible: the global, the alias, the event handler user, the data folder `<profile>/aard-invclean-data/`. Package name `aard-invclean`.
- Lua 5.1. Pure modules in `src/invclean/` (`require("invclean.<name>")`), no Mudlet APIs. Parsers accept a string or an array of lines, never throw, and return nil/empty plus notes on bad input.
- `mudlet/main.lua` is wiring only. Everything it creates is recorded in `invclean` and removed by `invclean.teardown()` (re-run or `sysUninstallPackage`).
- Output from triggers and timers goes through `sayLater` (a `tempTimer(0)`): text echoed onto a line that is then deleted is lost.
- Object ids are Lua numbers and exceed 2^31: format them with `%.0f`, never `%d`.
- Version: `VERSION` in `tools/packager.lua` only. Settings: `config.lua` defaults; new settings need an entry in `config.TYPES`.
- Tests: `luajit aard-invclean/tests/run.lua`; add `tests/test_<name>.lua` and list it in `tests/run.lua`. `tests/fakemudlet.lua` runs the built script; `tests/mock.lua` is a virtual-time transport for the scanner; `tests/fixturedata.lua` gives rows and parsed invdetails from the fixtures.
- Data files in `<profile>/aard-invclean-data/`: `config.lua` (settings, read at load), `rules.lua` (read per plan), `cache.lua` (invdetails cache, written by the package), `marks.lua` (0.4.0, see "Marks"), `actions.log` (+ `.1`), `unknown-replies.txt`. 0.3.0's `refused.lua` is no longer read (no refusal had been recorded with it).
- Session 3 test helpers: `tests/actionworld.lua` (one item per category, with headers), the fake game in `tests/test_actions_glue.lua` (inventory changes with each by-id command). `tests/mock.lua` and `tests/fakemudlet.lua` accept a function as a response.

## Safety (read before adding any command)

### The Session 3 safety rules (verbatim from the user's brief)
1. One command builder, e.g. Actions.build(kind, id), is the ONLY way a mutating command is created. Allowed forms exactly: `sell <id>`, `keep <id>`, `drop <id>`, `sacrifice <id>` where <id> matches ^%d+$ (digits only). Plus the existing four read-only commands. Nothing else may ever be sent: no `destroy`, `unkeep`, `get`, `put`, `give`, no `sell all`, `drop all`, `sacrifice all`, no keyword arguments, no `confirm`. Extend test_safety.lua: fails if any other string is sent, and the source check verifies there is no other send( path.
2. Revalidate before every batch and every action: before executing, run a fresh `invdata` (and use cached invdetails). For each target id require: still present at top level; same name, level and type as in the plan snapshot; classification re-run NOW from fresh data and cached details. Drop (and report) any item that fails.
3. Allowed categories per action (re-checked at execution time, a crafted or stale link must not bypass this):
   - keep: any item that is not already KEPT and not in a bag.
   - sell: SELL, GEAR, REVIEW. Requires cached details (so never UNKNOWN), never KEPT, PROTECTED, OWNED, CONSUMABLE; never unique/held/owned; never nosell or value 0 (those are DISPOSE).
   - dispose (drop then sacrifice): DISPOSE, and GEAR/REVIEW items that are nosell or value 0. Requires details. Never KEPT, PROTECTED, OWNED, CONSUMABLE, unique/held.
   - OWNED items are NEVER acted on by this package. `destroy` needs `confirm`, is logged by the game and cannot be reversed, so it stays manual; the plan just lists them.
4. Items inside bags are never acted on.
5. Stop-on-anomaly: after each command, collect the reply lines up to the next prompt line (reuse the prompt regex/config from aard-inveq capture). Accept only the expected replies (use the Session 1 message parsers). On any unrecognized or error reply (e.g. "You can't do that here", "You don't see that", anything unknown), STOP the queue, do not send further commands, print the raw reply lines, and say what was and was not done. A 3 second reply timeout also stops the queue. `invclean stop` aborts at any time.
6. Dispose safety: only send `sacrifice <id>` immediately after a successful `drop <id>` ("You drop <name>." reply) for the same id. If the sacrifice reply is unrecognized, stop and tell the user the item may still be on the floor ("check `look`"). Dropping is never 100% safe (see help drop / reimburse): keep the drop-to-sacrifice gap as short as possible by sending the sacrifice as soon as the drop reply is seen, not after a fixed delay.
7. Everything sent and every reply line goes to <profile>/aard-invclean-data/actions.log (append, with timestamps; rotate or truncate at about 200 KB). Unknown replies are also written to <profile>/aard-invclean-data/unknown-replies.txt so the user can paste them back later (the message for a REWARDED sacrifice has never been captured; this is how we learn it).
8. Configurable pacing: actionDelayMs (default 300) between actions.

### Added in 0.4.0 (verbatim from the user's brief)
- A shop refusing an item does not prove it is worthless everywhere; disposal is irreversible; clean never disposes.

### How the code holds them
- **One `send()`**: `gateSend()` in `mudlet/main.lua`, which refuses anything `invclean.actions.isAllowed` rejects (the eight forms). The scanner (`Scanner:sendSafe`, read-only four only) and the executor (`Executor:sendAction`, which takes `kind, id` and calls `actions.build`) both send through it. `tests/test_safety.lua` counts the send paths, checks each guard, and fails if a string literal in code starts with a command word (`"sell `, `"destroy `, ...).
- Since 0.4.0, rule 3's "DISPOSE" reads as MARKED (the category that replaced it), and dispose takes MARKED items only: a GEAR/REVIEW item that is nosell or value 0 is automatically MARKED before it could be GEAR/REVIEW.
- The brief says "nine allowed forms" but lists eight (four read-only, four by id); the code allows exactly those eight.
- Rule 2: every execution (batch confirm, link click, typed `keep|mark|unmark <id>`) starts with a full scan; `actions.revalidate` checks id at top level, name/level/type against the snapshot (the plan's `model.index` for clicks, the confirmation list for batches; a typed command has no snapshot), then `classify` + `check` now. A batch where any item fails is cancelled as a whole and nothing is sent (the user confirmed that exact list); the executor checks each step again right before sending it and skips (reports) any that fail.
- Rule 3 reading: `check()` also refuses `keep` on OWNED (rule 3's last line: never acted on). `keep` needs no details, so an item whose owner is unknown (UNKNOWN, never deep-scanned) can be kept: harmless, and the UNKNOWN `[keep]` link is in the brief. sell/dispose refuse PROTECTED/CONSUMABLE/UNKNOWN before looking at details.
- 0.4.0 `check()` kinds: keep, sell (SELL/GEAR/REVIEW/REFUSED, details, never nosell or value 0), dispose (MARKED only, details), mark (SELL/GEAR/REVIEW/REFUSED, details), unmark (MARKED by a manual mark only). The executor runs only keep/sell/dispose (`actions.SENDS`); mark/unmark only write `marks.lua`. `clean` builds only `sell` steps, so it can never drop or sacrifice; the tests assert that no drop/sacrifice is sent by any clean run.
- Rule 5: the reply is the lines after the command up to the next prompt; a bare prompt before any reply line is skipped, a reply may start on the prompt's own line (fixture 07). `actions.judge` accepts exactly one expected line naming the item (count 1) and nothing else (keep: its NOTE paragraph). Channel/market lines inside a reply therefore stop the queue: deliberately strict.
- The glue feeds the executor a line only if it was already waiting before the line arrived: a scan that ends on `{/invdata}` and starts an action must not hand that line to the action as its reply (a real bug the glue tests found).
- No scan is started while actions run (`scanThen` / `invclean.start` refuse), so replies cannot interleave.
- **Serialization with aard-inveq (0.5.0):** `plan` and `clean` ask inveq first and start invclean's own scan only after its answer or after `inveqTimeoutSec` (30 s). While waiting (`invclean.gearWait`), every command that would scan refuses ("waiting for aard-inveq"); `invclean stop` ends the wait and ignores the late answer. No invclean scan starts while `inveq.api.isBusy()` is true (`blocked()` in the glue, used by `preflight`, `busy`, `scanThen`, `start`). inveq's reads (wearable, eqdata, compare, invdata) are sent by inveq and are not invclean sends: invclean's own sends are still the eight forms (`test_safety.lua`).
- **GEAR-CANDIDATE can never be sold by `clean` unless the user turns `cleanSkipCandidates` off:** `check("sell")` refuses the category without `sellCandidates`, which only a clean batch with that setting off carries; the pending batch stores its exclusions (`excludedIds`) and its inveq list, and `actions.pendingCtx` applies them at confirm and before every step whatever the caller passes, so a stale link, a crafted `invclean.click("sell", id)` or a tampered list fails revalidation. keep and mark of a candidate are allowed (explicit user actions). The last available inveq answer (`invclean.gearInfo`) is used for every classification (plan links, dispose, refreshMarks): an id is one object, so an old list can only protect; an unavailable answer clears it.
- Shop refusals are stored by id in `marks.lua` (kind "refused"); `classify` shows them as REFUSED, which `clean` still offers.

### Earlier notes (still true)
- `sell all` sells EVERYTHING unkept, including valuable unflagged items such as the user's bag (value 2000). Any future sell action must send explicit per-item or per-keyword commands, never a bare `sell all`, and must refuse to act on kept items.
- Items inside bags are not known to be protected from `sell all` / `drop all`. Do not assume they are.
- Sacrifice removed a worthless item even when the reply was "not impressed". The rewarded sacrifice reads `The Foundation gives you 6 gold coins for a bright orange suit.` (fixtures 12, 13) and is accepted since then. Some items crumble when dropped (`Some Bellybutton lint crumbles into dust.`, fixture 12): that line arrives after the sacrifice was already sent and counts as disposed.
- `sell all` prints nothing for items it skips: verify any action by re-reading the inventory.
- Type 10 "Trash" includes things the user wants (permits, passes, ID cards). Never treat a type as disposable by itself.
- **Shop keyword collisions:** `sell all.<keyword>` can hit items in other categories ("shoes" matches several armor pieces; name rules are substrings too, which is why the template says "school bus", not "bus", which matches "a businesslike skirt"). Resolved in Session 3 by never sending keywords: object ids only (`help objectid`). All four by-id commands are confirmed to work and reply like the name forms (fixtures 10, 11, 13).
- **CONSUMABLE exists because the user's Academy potions are flagged `nosell`.** Never let a `nosell` flag (or any mark or disposeNames rule) push a consumable into MARKED: the consumable check comes before every mark, and tests (`test_classify.lua`, "HAZARD" and the marks test; `test_actions_glue.lua`, "the nosell potion is CONSUMABLE, never marked") hold it there.
- The deep scan stops at the first timeout or reply-id mismatch, so a late reply can never be stored under the wrong item. The plan shows the rest as UNKNOWN.

## Classification order (invclean.classify, 0.5.0)
First match wins:
1. flag K → KEPT
2. clean name in `protectNames` → PROTECTED
3. `unique == 1` or details flag `held` → PROTECTED
4. details `owner` → OWNED (destroy by hand; never acted on)
5. type in `protectedTypes` → PROTECTED
6. needed details (see `needsDetails`) but none → UNKNOWN "no details"
7. type in `consumableTypes` → CONSUMABLE (never sold, marked or disposed)
8. a stored manual dispose mark (reason "user" or "refused by <keeper>") → MARKED
8b. (0.5.0) aard-inveq names the id as an upgrade or empty-slot candidate (`ctx.candidates`) → GEAR-CANDIDATE "upgrade for <slot> (+N)" / "fills empty <slot>"
9. details flag `nosell` → MARKED "nosell" (automatic)
10. details value 0 → MARKED "value 0" (automatic)
11. `sellNames` → SELL
12. `disposeNames` → MARKED "rule" (automatic)
13. a stored refusal (kind "refused") → REFUSED "refused by <keeper>"
14. type in `gearTypes` → GEAR (gearPolicy "review") or SELL (gearPolicy "sell")
15. type in `sellTypes` → SELL
16. anything else (normally `reviewTypes`) → REVIEW

0.5.0: GEAR-CANDIDATE sits right after the manual mark, so an explicit "mark for disposal" still wins, but nosell / value 0 / sellNames / disposeNames / a refusal / gearPolicy "sell" can no longer turn an item inveq wants into something clean sells or dispose takes. It does not require `gearTypes` (whatever inveq lists is wearable). UNKNOWN (no details) still comes first. In the plan its section ("GEAR - inveq upgrade / empty-slot candidates") is shown only when inveq answered; the category order is SELL, GEAR-CANDIDATE, GEAR, REVIEW, ...

Changes from 0.3.0: DISPOSE is gone (MARKED and REFUSED replace it). Consumables moved before the name rules: a `sellNames` or `disposeNames` match on a potion no longer makes it SELL or DISPOSE; it stays CONSUMABLE (stricter). nosell / value 0 come before `sellNames` (such an item can never be sold, so no sell is attempted). An automatic reason stored in `marks.lua` is ignored by `classify`; automatic marks are re-derived from details and rules on every scan. `needsDetails(item)`: unkept, not protected by name or type, not a consumable type. Only top-level items are classified; bag contents and keys are never planned.

## Marks (`marks.lua`, invclean.marks)
- Keyed by object id (string, `%.0f`); entry `{ name, level, type, kind, reason, time, keeper }`.
- kind "dispose": reason "user" (clicked/typed), "refused by <keeper>" (marked from the REFUSED list), or automatic "nosell", "value 0", "rule". kind "refused": a shop refused it; keeper and time remembered; not a disposal mark. A refusal never replaces a disposal mark.
- After every fresh scan (`refreshMarks` in the glue): ids no longer carried at the top level are dropped, dispose marks of items now kept are dropped, and automatic marks are synced with the current details and rules (added, updated, or removed when the condition is gone). Manual marks are never touched by the sync. Saved when anything changed.
- Removed after a successful sell, dispose or keep of that item. A failed sacrifice keeps the mark (the item may be on the floor; the next scan drops the mark if it is no longer carried).
- `unmark` of a "refused by" mark restores the refusal. Automatic marks cannot be unmarked: `[keep]` the item instead.
- Corrupt or unreadable file: one warning line, start empty; rewritten on the next change. `invclean marks clear` needs `invclean marks clear confirm`.

## Batches (invclean.actions.prepare)
- `clean`: action sell; SELL + REFUSED, plus GEAR (`cleanGear`, default true) and REVIEW (`cleanReview`, default true); GEAR-CANDIDATE only with `cleanSkipCandidates = false`. Confirmation screen grouped by category, list value total (not the shop price), then "Excluded (inveq says these may be upgrades): N" and "Excluded (just above your level): N" (`gearLevelMargin` > 0 and a GMCP level) with name, level and id. The eqcheck reminder: none when inveq answered and candidates are skipped; two `!! ... !!` lines when inveq was not available and gear is in the list; the plain line otherwise.
- `dispose`: action dispose (drop, then sacrifice); every MARKED item.
- `markall`: action mark (local); every REFUSED item. Opened by `[mark all N for disposal]`; confirm writes marks only.
- One pending list at a time; 60 s expiry; any fresh scan that shows a change to one of its items cancels it; confirm re-scans and cancels the whole list if any item fails (nothing sent).

## Rules file
`<profile>/aard-invclean-data/rules.lua` returns `{ protectNames, sellNames, disposeNames, sellTypes, gearPolicy, [protectedTypes, consumableTypes, gearTypes, reviewTypes] }`. Template in `invclean.rules.TEMPLATE`, written when missing. Read again on every `invclean plan` (and `deep`, `rules`) in an empty environment. Names: case-insensitive substring of the clean name, `pat:` = Lua pattern on the clean name as is. Syntax/runtime error or any wrong value → one line and the defaults (which carry the template's protectNames). Unknown keys → warning only.

## Roadmap
- ~~**Session 2:** deep scan via `invdetails` with a cache; classify every unkept item; a rules file; `invclean plan`, a dry run.~~ Done in 0.2.0.
- ~~**Session 3:** by-id actions (sell, keep, drop + sacrifice) with links, confirmation, revalidation, stop-on-anomaly, logs, shop-refused list.~~ Done in 0.3.0. Owned items (destroy) stay manual for good.
- ~~**Workflow rework:** marks, clean (sell only), REFUSED, MARKED, bulk dispose.~~ Done in 0.4.0.
- ~~**Session 4:** optional hook to aard-inveq (`inveq.api.getCandidates`; GEAR-CANDIDATE kept out of `clean`).~~ Done in 0.5.0 (aard-inveq 0.5.0 too).
- **Session 5:** consumables dashboard: potions, pills and food grouped by effect, spell names via `showskill` with a cache file, low-stock warnings, key expiry alerts.
- **Later candidate:** stash kept items into a bag with `put <id> <bag id>`. This needs the allowlist extended deliberately (a ninth form, its own builder rule, safety tests and the user's go-ahead); today `put` is forbidden.
