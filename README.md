# Aardwolf-scripts

Mudlet (Lua) scripts for [Aardwolf](https://www.aardwolf.com/). Each script family lives in its own folder and builds into one Mudlet package you install with the Package Manager.

<!-- guide:start (copied from aard-scripts/docs/guide.md; edit that file, a test checks this copy) -->
## How to use it

1. Go on a hunt.
2. Return to a safe room.
3. Run `eqcheck` and click the [wear] links to upgrade your equipment.
4. Run `invclean plan` to see what would be sold.
5. Run `invclean keep <id>` for anything you want to keep.
6. At a shop, run `invclean clean` to sell the rest. Items the shop refuses go on a REFUSED list: mark the ones you want gone with `invclean mark <id>` (or leave them and try another shop).
7. Anywhere, run `invclean dispose` to drop and sacrifice everything you marked (it shows a confirmation screen first).
8. Repeat.

### If something looks wrong

- `invclean stop` aborts a run.
- `invclean log` shows what it did.
- `invclean marks` shows what is marked.
- `invclean unmark <id>` changes your mind.
- `aard status` shows the state of the inventory data.
- `aard help` lists everything.
<!-- guide:end -->

> **Beta:** aard-scripts is a pre-1.0 beta from a player, not made or endorsed by Aardwolf or Mudlet; expect rough edges and report problems in Issues.

## Install (aard-scripts)

1. Open the repository's **[Releases](https://github.com/elsoragigante/aardwolf-scripts/releases)** page and download `aard-scripts-<version>.mpackage` from the newest release. Betas are marked **Pre-release**; until 1.0 the newest release is usually one of those. The `.sha256` file next to it holds the file's checksum.
2. In Mudlet: **Package Manager → Install**, pick the downloaded file. Type `aard help` to check it loaded; `aard guide` prints the steps above in the game window.
3. **Updating:** Mudlet does not install a package over one that is already installed, so first uninstall `aard-scripts` in the Package Manager, then install the new file. Your settings and data in `<profile>/aard-scripts-data/` are kept.
4. **If you used the old standalone packages:** uninstall `aard-inveq` and `aard-invclean` before or right after installing aard-scripts (0.3.0 or later), then restart Mudlet. Their settings (and invclean's rules, marks and details cache) are imported once. See [Moving from aard-inveq](aard-scripts/README.md#moving-from-aard-inveq-to-the-built-in-eqcheck) and [Moving from aard-invclean](aard-scripts/README.md#moving-from-aard-invclean-to-the-built-in-invclean).

What changed in each version: [`aard-scripts/CHANGELOG.md`](aard-scripts/CHANGELOG.md). How releases are made: [`aard-scripts/docs/releasing.md`](aard-scripts/docs/releasing.md). The other packages (aard-inveq, aard-invclean, aard-baseui) are not released; build them from source (each README).

## Status and what it sends

> **Beta, unofficial.** These are third-party scripts written by a player. They are not made, reviewed or endorsed by Aardwolf or by Mudlet, and they are still in beta: expect rough edges and report problems in the repository's Issues. You are responsible for using them within Aardwolf's rules.
>
> **What they send to the game.** aard-scripts sends only read-only commands on its own (`invdata`, `eqdata`, `keyring data`, `invmon`, `wearable`, `compare <slot> wearable`, `invdetails <id>`), all through one allowlist that the tests check against hostile game output. Commands that change anything are sent only on your click or confirmation, each right after a fresh read of that item: `wear <id>` from a `[wear]` link, and invclean's `sell <id>`, `keep <id>`, `drop <id>` + `sacrifice <id>` (never `destroy`, never keywords or `all`). Details: the "Safety" section of [`aard-scripts/CLAUDE.md`](aard-scripts/CLAUDE.md) and [`aard-scripts/README.md`](aard-scripts/README.md).

## Families

| Folder | What it does |
|---|---|
| [`aard-inveq/`](aard-inveq/README.md) | `eqcheck`: compares carried equipment with worn equipment and lists upgrades and items for empty slots. 0.5.0: a small read-only API (`inveq.api.getCandidates`, [`docs/api.md`](aard-inveq/docs/api.md)) other packages can ask which carried items are upgrades (0.5.0 not yet run in Mudlet) |
| [`aard-invclean/`](aard-invclean/README.md) | `invclean`: inventory report, `invdetails` deep scan with a cache, `invclean plan` driven by a rules file, and the cleanup loop: keep, clean (sell only) at a shop, mark what shops refuse, one bulk dispose; every command by object id, confirmed, re-checked, stopped on any unknown reply. 0.5.0: asks aard-inveq (when installed) which gear is an upgrade or fits an empty slot, and `clean` leaves those items alone. By-id keep/sell/drop/sacrifice and a 0.4.0 plan and clean checked in Mudlet; 0.5.0 not yet |
| [`aard-scripts/`](aard-scripts/README.md) | The merged package in progress: one shared inventory model (seeding scan, kept current by `invmon` events, `aard verify` with a drift log) for the features of aard-inveq and aard-invclean, which move into it in later sessions. 0.1.1 (Session A) is the core; scan, invmon events and verify checked once in Mudlet. 0.2.x (Session B): aard-inveq's `eqcheck` on the model, cached by gear generation (checked in Mudlet). 0.3.0 (Session C): aard-invclean's `invclean` on the model, with a fresh read of each item before every sell/keep/drop, replies matched by item name, and a one-time import of aard-invclean's data; it steps aside while the old aard-invclean is installed (not yet run in Mudlet) |
| [`aard-baseui/`](aard-baseui/README.md) | An edited copy of the script from Mudlet's base UI with an Aardwolf text map panel, packaged so it can be edited in the repository and rebuilt |

## How the repository is organized

- **One folder per family**, named `aard-<name>`, each with its own README, tests and build. A family builds one self-contained `.mpackage`; no family needs another.
- **A unique prefix per family** (`inveq` for aard-inveq) for everything visible in Mudlet: globals, aliases, event handlers, data folders. Families never clash when installed together.
- **Pure Lua in `src/`**, tested outside Mudlet with LuaJIT: `luajit aard-<name>/tests/run.lua`. Mudlet-specific code stays in a thin `mudlet/` layer.
- **Recorder first:** real game output is captured into `fixtures/` before a parser is written for it, and `docs/formats.md` describes each format.

- **CI:** `.github/workflows/test.yml` runs every package's tests on each push to `main` and on pull requests; `.github/workflows/release.yml` builds and publishes aard-scripts when a `v*` tag is pushed.

See [`CLAUDE.md`](CLAUDE.md) for the working conventions (branches, commits, tests, versions).
