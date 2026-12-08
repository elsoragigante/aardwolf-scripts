# Aardwolf-scripts

Mudlet (Lua) scripts for [Aardwolf](https://www.aardwolf.com/). Each script family lives in its own folder and builds into one Mudlet package you install with the Package Manager.

## Families

| Folder | What it does |
|---|---|
| [`aard-inveq/`](aard-inveq/README.md) | `eqcheck`: compares carried equipment with worn equipment and lists upgrades and items for empty slots. 0.5.0: a small read-only API (`inveq.api.getCandidates`, [`docs/api.md`](aard-inveq/docs/api.md)) other packages can ask which carried items are upgrades (0.5.0 not yet run in Mudlet) |
| [`aard-invclean/`](aard-invclean/README.md) | `invclean`: inventory report, `invdetails` deep scan with a cache, `invclean plan` driven by a rules file, and the cleanup loop: keep, clean (sell only) at a shop, mark what shops refuse, one bulk dispose; every command by object id, confirmed, re-checked, stopped on any unknown reply. 0.5.0: asks aard-inveq (when installed) which gear is an upgrade or fits an empty slot, and `clean` leaves those items alone. By-id keep/sell/drop/sacrifice and a 0.4.0 plan and clean checked in Mudlet; 0.5.0 not yet |
| [`aard-scripts/`](aard-scripts/README.md) | The merged package in progress: one shared inventory model (seeding scan, kept current by `invmon` events, `aard verify` with a drift log) for the features of aard-inveq and aard-invclean, which move into it in later sessions. 0.1.1 (Session A) is the core; scan, invmon events and verify checked once in Mudlet. 0.2.0 (Session B): aard-inveq's `eqcheck` on the model, cached by gear generation, with aard-inveq's API as a compatibility shim for aard-invclean (it steps aside while aard-inveq is installed; not yet run in Mudlet) |
| [`aard-baseui/`](aard-baseui/README.md) | An edited copy of the script from Mudlet's base UI with an Aardwolf text map panel, packaged so it can be edited in the repository and rebuilt |

## How the repository is organized

- **One folder per family**, named `aard-<name>`, each with its own README, tests and build. A family builds one self-contained `.mpackage`; no family needs another.
- **A unique prefix per family** (`inveq` for aard-inveq) for everything visible in Mudlet: globals, aliases, event handlers, data folders. Families never clash when installed together.
- **Pure Lua in `src/`**, tested outside Mudlet with LuaJIT: `luajit aard-<name>/tests/run.lua`. Mudlet-specific code stays in a thin `mudlet/` layer.
- **Recorder first:** real game output is captured into `fixtures/` before a parser is written for it, and `docs/formats.md` describes each format.

See [`CLAUDE.md`](CLAUDE.md) for the working conventions (branches, commits, tests).
