# aard-scripts

One Mudlet package for Aardwolf that will hold the features of aard-inveq and aard-invclean on top of a single shared inventory model: one scan, kept current by the game's `invmon` events, checked by `verify`.

**0.1.x (Session A) is the core only and is read-only.** It sends nothing but `invdata`, `invdata <id>`, `eqdata`, `keyring data` and `invmon`. The old packages keep working until their features move here (see `CLAUDE.md`, "Roadmap"). 0.1.0 was run once in Mudlet (install, scan, invmon, remove/wear, verify); the rest of the checklist is in `docs/mudlet.md`.

## Commands

| Command | |
|---|---|
| `aard help` | the list |
| `aard status` | model age, counts (carried, worn, in bags, keys), invmon state, events applied, drifts seen, dirty items, uncertain flag, generation numbers |
| `aard scan` | full scan: `invdata`, `eqdata`, `keyring data`, then `invdata <id>` for each bag; the model is replaced only when every read finished |
| `aard verify` | one `invdata`, compared with the model and applied; drift goes to `drift.log` |
| `aard invmon on\|off\|status` | the inventory update tags (turned on at the first prompt unless aard-invclean is installed) |
| `aard events` | the last 20 inventory events |
| `aard stop` | abort a scan, verify or toggle |
| `aard debug on\|off` | keep raw tags and blocks on screen, echo debug lines |

The raw `{invmon}`, `{invitem}` and data lines are hidden; a line with any other text is never hidden.

## Settings

`<profile>/aard-scripts-data/config.lua`, e.g. `return { modelMaxAgeSec = 900 }`. A bad value keeps the default and prints one warning line. Settings and defaults: `src/aard/config.lua`. The same folder holds `drift.log`.

## Build and test

```bash
luajit aard-scripts/tools/build.lua
```

```bash
luajit aard-scripts/tests/run.lua
```

Docs: [`docs/formats.md`](docs/formats.md) (what the game prints), [`docs/api.md`](docs/api.md) (the internal API), [`docs/mudlet.md`](docs/mudlet.md) (Mudlet APIs, install, manual checklist).
