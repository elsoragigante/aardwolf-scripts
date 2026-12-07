# aard-inveq: notes for future sessions

## Goal
A Mudlet package for Aardwolf that compares carried equipment with worn equipment and highlights upgrades, including items that fit an empty slot. Done: the parsing layer, the capture/scan layer, the Mudlet glue, the recorder and the package build. Next: upgrade analysis (Session 3).

## Boundaries
- Work only inside `aard-inveq/`. Don't touch sibling folders in `Aardwolf-scripts/`, and don't add files at the repo root without asking.
- `fixtures/` holds real captures. Don't edit them. To cover a case they lack, put a synthetic line in the test itself.
- Don't guess at unknown game formats (listed in `docs/formats.md`). Ask the user for a capture.

## Conventions
- Lua 5.1 (what Mudlet embeds; see https://wiki.mudlet.org/w/Manual:Introduction). No `goto`, `//`, bitwise operators, `table.unpack` or the `utf8` library.
- `src/inveq/*.lua` are pure modules (`local M = {} ... return M`). Load them with `require("inveq.<name>")` and `src/` on `package.path`. Keep Mudlet APIs out of them.
- Parsers take a string or an array of lines, and return plain tables.
- Mudlet code goes only in `mudlet/main.lua`, and only wiring: no parsing or decisions there. Anything it creates is recorded in the `inveq` global and removed by `inveq.teardown()`.
- Everything Mudlet-visible uses the prefix `inveq` (the global, alias, trigger code). The package name is `aard-inveq`. No dependencies on other packages in this repo.
- Build with `luajit aard-inveq/tools/build.lua`; `build/` is not committed. `docs/mudlet.md` lists the Mudlet APIs used and what is unverified.
- Object ids are Lua numbers. They are the only reliable key: names get cut off and colored.

## Tests
`luajit aard-inveq/tests/run.lua` (LuaJIT is installed through Homebrew). The runner is plain Lua with no busted. To add a test file, create `tests/test_<name>.lua` and list it in `tests/run.lua`.
