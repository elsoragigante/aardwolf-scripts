# Aardwolf-scripts: conventions for every session

Mudlet (Lua) scripts for the MUD Aardwolf. Each family's own `CLAUDE.md` adds its details; this file holds the rules they share.

## Layout
- One folder per script family, named `aard-<name>` (for example `aard-inveq/`). Work inside the family you were asked about; don't touch the others.
- Each family builds one self-contained installable (a Mudlet package, `aard-<name>.mpackage`). No family depends on another one or on files outside its package.
- Nothing else lives at the root besides this file, `README.md` and `.gitignore`. Ask before adding anything here.

## Names
- Each family picks one unique prefix (aard-inveq uses `inveq`) and uses it for everything Mudlet can see: the global table, aliases, event handler names, settings and data folders (`<profile>/aard-<name>-data/`). Two families never share a prefix. Any exception (an alias the user asked for by name) is written down in the family's `CLAUDE.md`.

## Code and tests
- Pure Lua 5.1 (what Mudlet embeds) in `src/<prefix>/`: parsing and decisions, no Mudlet APIs, so it runs and is tested outside Mudlet.
- Mudlet glue in `mudlet/`: wiring only. Everything it creates is removed on uninstall.
- Tests: `luajit aard-<name>/tests/run.lua`, plain Lua with no frameworks. All tests pass before a commit.
- Mudlet APIs are checked against the Mudlet wiki or source and listed in the family's `docs/mudlet.md`, with what could not be verified.

## Game output: recorder first
- `fixtures/` holds real captured game output, one command per file. Never edit it.
- Before writing a parser for a new command, capture its real output (the family's recorder, or a copy from the Mudlet console) and add it to `fixtures/`. Don't guess at a format: ask the user for a capture.
- `docs/formats.md` is the source of truth for each format: examples, fields, and what is still unknown. Update it with the parser.

## Git
- One branch per session (for example `session-4-polish`), started from an up-to-date `main`. Commit there.
- Ask the user before pushing or merging.
- Never commit `build/` output.
