# aard-scripts internal API (version 1)

For the later sessions of this package (B: aard-inveq's features, C: aard-invclean's). It lives in the package's own global, `aard.api` (`src/aard/api.lua`). Other packages should not depend on it: Session D retires the old packages instead. (The one exception, temporary: the `inveq` shim at the end of this file.)

## Rules

- Every function catches its own errors: a failure returns `nil, "error: ..."` instead of throwing.
- Views return copies; changing them never changes the model.
- Callbacks run exactly once, inside `pcall`, never synchronously (always on a later timer tick).
- Nothing in the API sends anything except what `ensure` (a full scan) and `verify` (one `invdata`, or a full scan when the model is empty or uncertain) need.
- **Caches serve display and planning. Every mutating action must re-read the item's place immediately before acting (`verify`, or `engine:verifyScopes` for one scope) and revalidate its targets against the result** (present, in the same place, same name/level/type/flags and category where it matters). The [wear] link does (`aard.eq.wearClick`, Session B); so does every invclean sell/keep/drop+sacrifice (`aard.ic`, Session C, below).

## Items

```lua
{
  id = 3887164451,            -- object id (a Lua number; format with %.0f)
  flags = { K = true, H = true }, flagString = "KH",
  rawName = "@CAcademy Refresh Potion@w", name = "Academy Refresh Potion",
  level = 1, type = 8, typeName = "Potion", unique = 0,
  wearloc = -1,               -- slot number when worn
  timerAt = nil,              -- absolute expiry (same base as os.time()), nil = no timer
  containerId = nil,          -- the bag's id when inside one
  onKeyring = false,
  source = "invdata",         -- "invdata" | "eqdata" | "keyring" | "invitem" | "event"
  dirty = false,              -- true: an event left it incomplete; a refresh is due
  updatedAt = 1765200000,
  seq = 12,                   -- first-seen order
}
```

A dirty stub (an event for an unknown id) has `name = "?"` and no level/type until it is refreshed.

## Functions

| Function | Returns |
|---|---|
| `api.version` | `1` |
| `api.carried()` | top-level, not worn, not on the keyring (in first-seen order) |
| `api.worn()` | worn items |
| `api.keyring()` | keys |
| `api.contents(bagId)` | a bag's contents |
| `api.item(id)` | one item or nil |
| `api.location(id)` | `"carried"`, `"worn"`, `"bag"`, `"keyring"` or nil |
| `api.counts()` | `{ carried, worn, inBags, keys, total, dirty, bags }` |
| `api.generation()` | +1 on ANY change |
| `api.gearGeneration()` | +1 only when gear changes: an item worn or removed; a wearable-type item (Light 1, Weapon 5, Treasure 6, Armor 7) added, removed, moved in or out of a bag/keyring, or its level changed; the character level changed (`gmcp.char.status.level`). Flags (keep) never count. Cache gear analysis by this number |
| `api.charLevel()` | the GMCP level or nil |
| `api.onChange(fn)` | an unsubscribe function. `fn(changeType, ids, info)`: changeType `add`, `update`, `remove`, `move`, `wear`, `unwear`, `dirty`, `level`, `replace` (full scan), `scope` (a verify/refresh applied); `ids` the object ids; `info = { generation, gearGeneration, gear }`. Errors in `fn` are caught |
| `api.ensure(cb)` | `cb(ok, err)`: seeds the model when it was never scanned, is uncertain, or is stale (no invmon events and older than `modelMaxAgeSec`); concurrent calls share one scan |
| `api.verify(cb)` | `cb(report)`: see below |
| `api.isBusy()` | a scan, verify, refresh or toggle is running |
| `api.isStale()` | see `ensure` |
| `api.status()` | the table behind `aard status` |

### verify report

```lua
{
  status = "ok" | "failed" | "stopped" | "busy",
  ok = true,            -- no unexplained difference
  added = { row, ... },             -- in the fresh invdata, not in the model
  removed = { item, ... },          -- carried in the model, not in invdata
  changed = { { id, name, fields = { "flags", "location", ... }, before, after, expected }, ... },
  rescanned = true,     -- the model was empty or uncertain: a full scan was done
  error = "...",        -- when status ~= "ok"
}
```

An entry is `expected` (not drift) when the model item was dirty or an event touched that id while the read ran. The fresh data is always applied. Unexplained drift is appended to `<profile>/aard-scripts-data/drift.log` with the last `driftEvents` events.

## Session B additions

- `engine:addFeeder(f)`, `engine:claim(kind)` / `engine:release(job)`, `engine:readScopes(scopes, cb)` (internal, for `aard.eq`; see `src/aard/engine.lua`). `readScopes({ "carried", "worn" })` is eqcheck's cheap refresh: one `invdata`, one `eqdata`, applied with `applyScope` (so `generation` / `gearGeneration` move exactly when something changed), events during the read replayed, no drift recorded (the caller reads because the model may be behind).
- `isBusy()` is also true while eqcheck, a deep lookup or a recording runs.

## Session C additions (invclean)

Engine (`src/aard/engine.lua`), internal, for `aard.ic`:

- `engine:verifyScopes(scopes, opts, cb)`: re-read `scopes` (normally ONE: `"carried"` = `invdata`, or `{ bag = id }` = `invdata <id>`), apply them to the model (`applyScope`), replay the events of the read, and call back with `{ status, ok, added, removed, changed, sent, error }`. An entry is `expected` when an event touched the id during the read, the item was dirty, or `opts.expected[id]` (ids our own actions changed). `opts.drift = true` writes unexpected entries to drift.log (`opts.label`). invclean passes `drift` only while invmon is on (without events every difference is normal).
- `engine.scopeReadAt[key]`: when a scope was last read and applied (`"carried"`, `"worn"`, `"keyring"`, `"bag:<id>"`; `engine.scopeKey(scope)`); every scan, verify, read and refresh records it.
- `engine:onEvent(fn)`: `fn(ev)` after each `{invmon}` / `{invitem}` tag was applied (returns a remove function). invclean's confirmations use it.
- `engine:noteDrift(label, lines)`: a drift.log entry that is not a diff (a missing or wrong invmon confirmation).
- `engine:hideNextPrompt()`: called right before a mutating send that follows our own read; the bare prompt closing the read is hidden.
- `engine.unverified` (`aard.unverified`): samples of invmon actions without a real capture to `unverified-events.log` (docs/mudlet.md).

The in-process gear analysis: `aard.ic` asks `aard.eq.api.public.getCandidates({}, cb)` (the table below, called directly, never through the global) through aard-invclean's own client (`ic_gear.inveqCandidates`, its `inveqTimeoutSec` watchdog). So the answer is exactly eqcheck's lists, from the same analysis cache (a cached analysis costs zero commands), with the same busy/timeout/maxAge rules.

invclean's verify rule (`IC:verifyStep`): before each action one `verifyScopes` read of where the model has the item (unless `verifyEvery` > 1 and this step is not due, see README); then the item must still be carried, with the name, level, type, flags and category it had in the plan, and pass aard-invclean's `actions.revalidate` on the fresh model. A difference the model expected skips the item (nothing sent, "re-planned"); one it did not expect stops the run as an anomaly. drift.log gets the unexpected differences (with invmon on).

## The `inveq` shim (aard-inveq's API, version 1) — the global is published only for the old aard-invclean; TO BE REMOVED in Session D

**Since 0.3.0** the global is published only while the OLD aard-invclean is installed (its only client) and aard-inveq is not; our own invclean calls the same table in process. Before 0.3.0: while aard-inveq is **not** installed, aard-scripts published the global

```lua
inveq = { _package = "aard-scripts", api = { version = 1, getCandidates = fn, isBusy = fn } }
```

with exactly the contract of `aard-inveq/docs/api.md` (version 1), so aard-invclean 0.5.x keeps working unchanged after aard-inveq is uninstalled. Code: `src/aard/eq_api.lua` (ported from `inveq.api`), wired in `mudlet/main.lua`; tests: `tests/test_eq_api.lua` (aard-inveq's 17 tests, ported), `tests/test_eq_shim.lua` (aard-invclean's client rules replicated: `gear.inveqCandidates` cannot be required across packages).

- `getCandidates(opts, callback)`: `callback(result)` exactly once, inside `pcall`, possibly before the call returns; returns `false` without a callback function. `result = { ok, error, detail, upgrades = { { id, slot, score, wornScore, diff, name, level } }, emptySlot = { { id, slot, slots, score, name, level } }, unchecked = { slot }, skipped = { { slot, reason } }, warnings, time }`; ids are Lua numbers (format `%.0f`); every id of a merged duplicate is listed; on failure every list is empty.
- Errors: `"busy"` (eqcheck, deep, a recording, or any model read/scan/toggle is running; nothing started), `"timeout"` (a read got no reply, `detail` says which, or no result within `opts.timeout`, default 60 s: the run is stopped), `"stopped"` (`aard stop` / `inveq stop` / uninstall), `"scan failed"`, `"not ready: ..."`, `"internal error: ..."`.
- `opts.maxAge`: the last analysis (eqcheck's or the API's) is returned without anything sent when its data is at most that old. Without `maxAge`, eqcheck's pipeline runs: the cheap refresh when the model is not trusted, then the analysis cache (zero commands while the gear generation, level and settings are unchanged and it is younger than `eqAnalysisMaxAgeSec`), else the compare sweep. The lists are always those `eqcheck` would print.
- Commands it may send: those of `eqcheck` (`invdata`, `eqdata`, and for a first scan `keyring data` / `invdata <bag>`; `wearable`, `compare <slot> wearable`). Never `invdetails`, never anything that changes the character. Prints nothing.
- `isBusy()`: `true` while any of the above runs.
- No `teardown` field: aard-inveq's own script calls `inveq.teardown()` on whatever `inveq` it finds.

**Removal plan:** Session C moved invclean onto `aard.eq` directly (in process) and limited the global to the old aard-invclean. Session D removes the publication (`syncShim` and `aard.inveqShim` in `mudlet/main.lua`) with the old packages; `eq_api` stays as the in-process API. The `inveq` alias is aard-inveq's command set and stays.
