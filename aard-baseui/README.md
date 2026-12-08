# aard-baseui

A Mudlet package holding one script: an edited copy of the script from Mudlet's own base UI (the `mudlet-base-ui` package Mudlet installs into new profiles). The main edit is to the map section: on Aardwolf it shows the game's text map (the lines between `<MAPSTART>` and `<MAPEND>`) in its own console instead of the graphical mapper. Everything else is Mudlet's base UI: the vitals gauges, the chat tabs and the `baseui` command.

The repository keeps the script text so you can edit it as a Lua file and rebuild the package.

- Package: `aard-baseui`, version 1.0.0
- In the Script Editor: a folder `aard-baseui` containing one script `aard-baseui`
- Source: [`src/aard-baseui.lua`](src/aard-baseui.lua). The package script is this file byte for byte.

## Credit and license

The script is from Mudlet's built-in base UI ([wiki: Base UI](https://wiki.mudlet.org/w/Manual:Mudlet_User_Interface)), part of the [Mudlet](https://www.mudlet.org/) project, and was edited for Aardwolf by elsoragigante.

The script's comments name no author or license, and the wiki page on the base UI states none either. Mudlet itself is GPL-2.0-or-later, but I haven't confirmed that the bundled package's script falls under that license. Check before redistributing this copy.

## It needs Mudlet's own base UI package

This package holds only the script. The rest comes from Mudlet's `mudlet-base-ui` package, which must stay installed:

- the trigger folder **"Mudlet base UI chat capture"** with its gates "BaseUI chat: tells", "BaseUI chat: speech" and "BaseUI chat: channel tags" (the script switches the folder by that name),
- the **`baseui`** alias, which calls `BaseUI.alias`.

Keep those enabled. In `mudlet-base-ui`, disable **only the script items**. They define the same `BaseUI` global, and two copies running would fight over it.

## Change from the copy as it was in Mudlet

One line differs from the text that was in the Script Editor (line 47):

```lua
local ownPackage = "aard-baseui"   -- was "mudlet-base-ui"
```

The script tears its interface down on `sysUninstallPackage` only when the package being removed has this name. With the old value, uninstalling aard-baseui would have left the dock and its handlers running. Uninstalling Mudlet's own package would also have torn this UI down. A test checks that the line still matches the package name.

## Edit, build, install

Edit `src/aard-baseui.lua`, then from the repository root:

```bash
luajit aard-baseui/tools/build.lua
```

```bash
luajit aard-baseui/tests/run.lua
```

The build writes `aard-baseui/build/aard-baseui.mpackage`. It needs `zip`, and the tests also need `unzip` and `xmllint`, all present on macOS. `build/` is not committed.

**Install:** Mudlet → Package Manager → Install → pick `aard-baseui.mpackage`.

**Reload after an edit:** Mudlet refuses to install a package name that is already installed, so a rebuild never creates a duplicate. To load a new build, uninstall `aard-baseui` in the Package Manager, then install the new file. Uninstalling runs the script's own cleanup, which deletes `base_ui_settings.lua` and each section's saved position, so the look and the section positions go back to their defaults. For a quick test without reinstalling, paste the new text into the `aard-baseui` script in the Script Editor and save. Saving runs the script again. The next reinstall replaces that text.

**Roll back:**
- *To an earlier version of this package:* check out the older `src/aard-baseui.lua` (`git log -- aard-baseui/src`), rebuild, uninstall, install.
- *To the script you had before this package:* uninstall `aard-baseui`, restart Mudlet, then turn your old script item in `mudlet-base-ui` back on. If you deleted it, recreate it from the backup copy of its text.

## Known limits

- Uninstall cleanup does not kill the three `<MAPSTART>`/`<MAPEND>` temp triggers (`aardMapTriggers`). Restart Mudlet after uninstalling.
- `base_ui_settings.lua` is the same file Mudlet's own base UI script uses, so an uninstall of either one deletes the other's settings.
- The script registers its handlers by name (`"BaseUI.packageRemoved"` and others), so they call whichever script last wrote the `BaseUI` global. If Mudlet's original script is left enabled, uninstalling aard-baseui may not clean up. Keep the original disabled.

See [`docs/mudlet.md`](docs/mudlet.md) for the package format and what was checked.
