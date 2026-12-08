# aard-inveq public API (version 1)

aard-inveq 0.5.0 publishes a small read-only API in its own global table: `inveq.api`. Other packages (aard-invclean uses it) may ask which carried items inveq considers upgrades or candidates for an empty slot. The code is `src/inveq/api.lua`, wired in `mudlet/main.lua`; tests are in `tests/test_api.lua`.

## Rules for callers

- **Optional:** aard-inveq may not be installed, may be an older version, or may be uninstalled at any time. Treat a missing `inveq`, a missing `inveq.api`, or any `inveq.api.version` other than `1` as "not available", and carry on without it.
- **Always through `pcall`:** call every function inside `pcall` and treat an error as "not available". The API catches its own errors, but the caller must not depend on that.
- **No `require` between packages:** reach the API only through the `inveq` global at the moment of the call.
- **Your own timeout:** the API always calls back, but a caller should still give up after its own time limit (aard-invclean: 30 s) and ignore a late callback.
- **Do not send game commands while waiting:** inveq is reading the game's replies. Start your own scan only after the callback (or after your timeout).

## `inveq.api.version`

The number `1`. A later version that changes the result shape or the rules will use a different number.

## `inveq.api.getCandidates(opts, callback)`

Runs the same scan and analysis as `eqcheck` (not `eqcheck deep`), without printing the report or any other line, and calls `callback(result)` exactly once. Returns `true` (or `false` when `callback` is not a function; nothing is started then).

The callback may run **before** `getCandidates` returns (busy, a cached result, a scan that cannot start). It runs inside `pcall`: an error in the callback is swallowed.

Game commands sent: only those `eqcheck` sends: `wearable` (once per session, then cached), `eqdata`, `compare <slot> wearable` for each occupied slot, `invdata`. Nothing else, never `invdetails`, never a command that changes the character. While it scans, inveq hides its captured lines and bare prompts from the screen exactly as during `eqcheck`.

`opts` (a table or nil):

| Key | Meaning |
|---|---|
| `maxAge` | seconds. If the last analysis (from `eqcheck` or this API) is at most this old, it is returned without a scan. Default: always scan. |
| `timeout` | seconds before the API gives up with error `"timeout"` and stops its scan. Default 60. |

### result

| Field | Value |
|---|---|
| `ok` | `true` when the lists below are valid |
| `error` | `nil` when ok; otherwise `"busy"`, `"timeout"`, `"stopped"`, `"scan failed"`, `"not ready: <why>"` or `"internal error: <message>"` |
| `detail` | `nil` or the scan's error text (for example `"eqdata: timeout"`) |
| `upgrades` | list of `{ id, slot, score, wornScore, diff, name, level }`: a carried item that beats what is worn in `slot` by `diff` (= `score - wornScore`, at least the user's `minDiff`) |
| `emptySlot` | list of `{ id, slot, slots, score, name, level }`: a carried item that fits an empty slot. `slot` is the first of the empty slots it fits (`slots` lists all of them, e.g. `medal2, medal3, medal4`) |
| `unchecked` | list of slot names inveq could not check (no worn item with that wear flag, e.g. `"above"`) |
| `skipped` | (0.5.1, additive) list of `{ slot, reason }`: empty slots inveq deliberately does not suggest anything for. `reason` is `"shield"` or `"held"` (the off-hand slot `second` while a shield is worn or an item is held: dual wield would remove them) or `"ignored"` (the user's `ignoreEmptySlots` setting). A skipped slot never appears in `emptySlot` or `unchecked` |
| `warnings` | list of the scan's errors that did not stop it (e.g. `"compare head: timeout"`; that slot is then not checked) |
| `time` | `os.time()` when the result was made |

On failure every list is empty.

Version stays 1 in 0.5.1: `skipped` is a new field, and a caller written for 0.5.0 that ignores it still gets correct lists. inveq's own rules decide what counts as a candidate; callers should take the lists as they are and not guess slots themselves.

- **`id` is a Lua number**: the full object id (it exceeds 2^31; format it with `string.format("%.0f", id)`, never `%d`).
- Each entry is one object. `eqcheck` merges identical items into one line (`a long sword (lvl 10) (24) x2  4001808540, 4002362004`); the API lists each id separately.
- The lists are exactly what the `eqcheck` report shows: the same settings apply (`minDiff`, `maxPerSlot`, `maxEmpty`, `ignoreSlots`, `ignoreEmptySlots`, `secondNeedsNoShield`). Items beyond `maxPerSlot` / `maxEmpty` are not listed. An id appears in both lists only if inveq's analysis puts it in both (in practice: not; upgrades are carried items for occupied slots, empty-slot candidates come from the compare table of a sibling slot).

### Errors

- `"busy"`: a scan, an `eqcheck deep` lookup or a recording is running (also a second `getCandidates` while one scans). Nothing is started.
- `"timeout"`: a step of the scan got no reply in time (`detail` says which), or no result within `opts.timeout`.
- `"stopped"`: the user typed `inveq stop`, or the package was uninstalled while it scanned.
- `"scan failed"`: the scan ended with an error that is not a timeout.

## `inveq.api.isBusy()`

`true` while inveq is scanning, looking up details or recording. A caller about to send its own read commands can check it to avoid mixing replies (aard-invclean does).
