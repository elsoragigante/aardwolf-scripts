# Aardwolf-scripts

Mudlet (Lua) scripts for [Aardwolf](https://www.aardwolf.com/). Each script family lives in its own folder and builds into one Mudlet package you install with the Package Manager.

## Families

| Folder | What it does |
|---|---|
| [`aard-inveq/`](aard-inveq/README.md) | `eqcheck`: compares carried equipment with worn equipment and lists upgrades and items for empty slots |
| [`aard-invclean/`](aard-invclean/README.md) | `invclean`: inventory report, `invdetails` deep scan with a cache, `invclean plan` driven by a rules file, and the cleanup loop: keep, clean (sell only) at a shop, mark what shops refuse, one bulk dispose; every command by object id, confirmed, re-checked, stopped on any unknown reply. 0.4.0 (by-id keep/sell/drop/sacrifice checked in Mudlet; 0.4.0 itself not yet) |
| [`aard-baseui/`](aard-baseui/README.md) | An edited copy of the script from Mudlet's base UI with an Aardwolf text map panel, packaged so it can be edited in the repository and rebuilt |

## How the repository is organized

- **One folder per family**, named `aard-<name>`, each with its own README, tests and build. A family builds one self-contained `.mpackage`; no family needs another.
- **A unique prefix per family** (`inveq` for aard-inveq) for everything visible in Mudlet: globals, aliases, event handlers, data folders. Families never clash when installed together.
- **Pure Lua in `src/`**, tested outside Mudlet with LuaJIT: `luajit aard-<name>/tests/run.lua`. Mudlet-specific code stays in a thin `mudlet/` layer.
- **Recorder first:** real game output is captured into `fixtures/` before a parser is written for it, and `docs/formats.md` describes each format.

See [`CLAUDE.md`](CLAUDE.md) for the working conventions (branches, commits, tests).
