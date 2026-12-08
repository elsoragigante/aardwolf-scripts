# aard-scripts internal API (version 1)

For the later sessions of this package (B: aard-inveq's features, C: aard-invclean's). It lives in the package's own global, `aard.api` (`src/aard/api.lua`). Other packages should not depend on it: Session D retires the old packages instead.

## Rules

- Every function catches its own errors: a failure returns `nil, "error: ..."` instead of throwing.
- Views return copies; changing them never changes the model.
- Callbacks run exactly once, inside `pcall`, never synchronously (always on a later timer tick).
- Nothing in the API sends anything except what `ensure` (a full scan) and `verify` (one `invdata`, or a full scan when the model is empty or uncertain) need.
- **Caches serve display and planning. Every mutating action (Sessions B-C) must call `verify` immediately before acting and revalidate its targets against the result** (present, same name/level/type/flags where it matters). Nothing in Session A acts.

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
