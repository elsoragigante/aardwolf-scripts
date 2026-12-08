# Mudlet: package format and what was checked

Checked on 2026-12-07 against the Mudlet wiki (Manual:Mudlet_Packages, Manual:Mudlet_User_Interface) and Mudlet's source on GitHub (`src/Host.cpp`, branch `development`: `installPackage`, `uninstallPackage`). The aard-inveq notes (`../aard-inveq/docs/mudlet.md`) also cover `src/dlgPackageExporter.cpp` and `src/XMLexport.cpp` and a real install of a package built the same way.

## Package format

- Wiki: packages are "in ZIP format, and commonly end with `.mpackage`".
- `config.lua` at the zip's root is run as sandboxed Lua. Its global `mpackage` is the installed package name; without it, the name comes from the file name. The wiki page doesn't describe `config.lua`. Fields read by name in `Host.cpp`: `mpackage`, `dependencies`, `mobile`. `author`, `title`, `description`, `version` and `created` are written the way Mudlet's own exporter writes them.
- Every `*.xml` (and `*.trigger`) at the zip's root is imported, in name order. Files in subfolders are skipped. No particular XML file name is required.
- The XML is the layout Mudlet's exporter writes: `<MudletPackage version="1.001">` with a `ScriptPackage` holding one `ScriptGroup` (`isFolder="yes"`) and one `Script`, each with `<packageName>aard-baseui</packageName>`.
- The script text is XML-escaped (`&`, `<`, `>`, and a CR as `&#13;`), so an XML parser reads back the source file exactly. The tests check this with xmllint.

## Install, reinstall, uninstall (Host.cpp)

- Installing a name that is already installed is refused: "A package called "%1" is already installed. Please uninstall it first or choose a different name." So a second install cannot create duplicates.
- Uninstall raises `sysUninstall` and `sysUninstallPackage` (argument: the package name) **before** anything is removed. It then removes the triggers, timers, aliases, actions, scripts and keys tagged with that package name, and deletes `<profile>/<package name>/`.
- The script's `BaseUI.packageRemoved` handler compares the argument with `ownPackage` (`"aard-baseui"`) and then runs `BaseUI.uninstall()`, while the script is still loaded.

## Mudlet's base UI (wiki, Manual:Mudlet_User_Interface)

- "The base UI is an ordinary package named `mudlet-base-ui`". It has been installed into new profiles since Mudlet 5.0 (every new profile since 5.0.1). The page does not say that it is reinstalled after an uninstall.
- Its chat triggers are "a plain trigger tree in the script editor, under the `mudlet-base-ui` package". Settings: `base_ui_settings.lua` in the profile directory.
- The page names no author or license.

## Not verified

- An install of `aard-baseui.mpackage` in Mudlet. Only the offline checks in `tests/run.lua` have run.
- That Qt's XML reader in Mudlet returns the script byte for byte. xmllint does, and the XML holds nothing beyond the five standard entities and `&#13;`.
- The exact contents of Mudlet's `mudlet-base-ui` package on the user's profile. The trigger and alias names come from the script's comments and code.
- How each unit's `uninstall(packageName)` matches items. Host.cpp's own comment points to the package name.
- The license of the base UI script.
