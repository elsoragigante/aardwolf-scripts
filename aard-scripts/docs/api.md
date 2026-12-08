# aard-scripts internal API (version 1)

For the later sessions of this package (B: aard-inveq's features, C: aard-invclean's). It lives in the package's own global, `aard.api` (`src/aard/api.lua`). Other packages should not depend on it: Session D retires the old packages instead. (The one exception, temporary: the `inveq` shim at the end of this file.)

## Rules

- Every function catches its own errors: a failure returns `nil, "error: ..."` instead of throwing.
- Views return copies; changing them never changes the model.
- Callbacks run exactly once, inside `pcall`, never synchronously (always on a later timer tick).
- Nothing in the API sends anything except what `ensure` (a full scan) and `verify` (one `invdata`, or a full scan when the model is empty or uncertain) need.
- **Caches serve display and planning. Every mutating action (Sessions B-C) must call `verify` immediately before acting and revalidate its targets against the result** (present, same name/level/type/flags where it matters). Session B's one mutating action, the [wear] link, does (`aard.eq.wearClick`).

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

## The `inveq` shim (aard-inveq's API, version 1) — TO BE REMOVED in Session C/D

While aard-inveq is **not** installed, aard-scripts publishes the global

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

**Removal plan:** Session C moves aard-invclean onto `aard.eq` directly; then the shim (`inveq` global, the `eq_api` publication, the `inveq` alias) goes. Session D removes it at the latest, with the old packages.
