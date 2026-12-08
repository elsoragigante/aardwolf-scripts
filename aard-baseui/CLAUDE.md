# aard-baseui: notes for future sessions

## What this is
A package for the user's own edited copy of the script from Mudlet's base UI (`mudlet-base-ui`). The text in `src/aard-baseui.lua` is the user's code, not ours. It differs from what they had in Mudlet only at line 47 (`ownPackage = "aard-baseui"`), which they approved.

## Rules
- Don't rewrite, reformat or rename anything inside `src/aard-baseui.lua`. Make only the edits the user asks for. The package must embed it byte for byte (tests check it).
- Repository-wide conventions are in `../CLAUDE.md`. Work only inside `aard-baseui/`.
- Ask before pushing: the repository is public, and the script's license is unconfirmed (see README).

## Exceptions to the root conventions (agreed with the user)
- No `src/<prefix>/` modules and no `mudlet/` glue: the whole package is the one script file.
- The names are Mudlet's, not an `aard-baseui` prefix: the global `BaseUI`, the `baseui` alias and the "Mudlet base UI chat capture" triggers (both from Mudlet's `mudlet-base-ui` package, which stays installed), the settings file `<profile>/base_ui_settings.lua`, and the global `aardMapTriggers`.
- No `fixtures/` or `docs/formats.md`: there are no parsers here.

## Build and test
- `luajit aard-baseui/tools/build.lua` writes `build/aard-baseui.mpackage` (copied from aard-inveq's tool: `config.lua` + one XML).
- `luajit aard-baseui/tests/run.lua` checks the build, the zip, the XML (xmllint), and that the embedded script equals the source.
- The version is `VERSION` in `tools/packager.lua`.
