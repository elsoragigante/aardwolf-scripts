-- Builds the parts of aard-baseui.mpackage. Lua 5.1, used by tools/build.lua
-- and by tests/run.lua. Not shipped to Mudlet.
--
-- The package holds one script folder with one Script item. The item's code is
-- src/aard-baseui.lua exactly as it is on disk: nothing is added, removed or
-- reformatted, only XML-escaped so Mudlet reads back the same bytes.
local M = {}

M.PACKAGE = "aard-baseui"
M.VERSION = "1.0.0"
M.AUTHOR = "elsoragigante"
M.TITLE = "Aardwolf base UI"
M.DESCRIPTION = "An edited copy of Mudlet's base UI script with an Aardwolf text map panel. Needs Mudlet's own mudlet-base-ui package for its chat triggers and baseui alias."
M.FOLDER = "aard-baseui"      -- script group in the Script Editor
M.SCRIPT = "aard-baseui"      -- script item inside it
M.SOURCE = "src/aard-baseui.lua"

local function readFile(path)
  local f = assert(io.open(path, "rb"), "cannot read " .. path)
  local s = f:read("*a")
  f:close()
  return s
end
M.readFile = readFile

-- The Script item's Lua code: the source file, byte for byte.
function M.script(root)
  return readFile(root .. "/" .. M.SOURCE)
end

-- Text content escaping. A carriage return is written as a character
-- reference because an XML parser turns a literal one into a line feed.
function M.xmlEscape(s)
  s = string.gsub(s, "&", "&amp;")
  s = string.gsub(s, "<", "&lt;")
  s = string.gsub(s, ">", "&gt;")
  s = string.gsub(s, "\r", "&#13;")
  return s
end

-- The package XML, in the layout Mudlet's own exporter writes. Every item
-- carries the package name so Mudlet's uninstall removes it.
function M.xml(script)
  local pkg = M.xmlEscape(M.PACKAGE)
  return table.concat({
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE MudletPackage>',
    '<MudletPackage version="1.001">',
    '    <TriggerPackage />',
    '    <TimerPackage />',
    '    <AliasPackage />',
    '    <ActionPackage />',
    '    <ScriptPackage>',
    '        <ScriptGroup isActive="yes" isFolder="yes">',
    '            <name>' .. M.xmlEscape(M.FOLDER) .. '</name>',
    '            <packageName>' .. pkg .. '</packageName>',
    '            <script></script>',
    '            <eventHandlerList />',
    '            <Script isActive="yes" isFolder="no">',
    '                <name>' .. M.xmlEscape(M.SCRIPT) .. '</name>',
    '                <packageName>' .. pkg .. '</packageName>',
    '                <script>' .. M.xmlEscape(script) .. '</script>',
    '                <eventHandlerList />',
    '            </Script>',
    '        </ScriptGroup>',
    '    </ScriptPackage>',
    '    <KeyPackage />',
    '    <HelpPackage>',
    '        <helpURL></helpURL>',
    '    </HelpPackage>',
    '</MudletPackage>',
    '',
  }, "\n")
end

local function q(s) return string.format("%q", s) end

-- config.lua, read by Mudlet's installer: `mpackage` is the installed name.
function M.config(created)
  return table.concat({
    "mpackage = " .. q(M.PACKAGE),
    "author = " .. q(M.AUTHOR),
    "title = " .. q(M.TITLE),
    "description = " .. q(M.DESCRIPTION),
    "version = " .. q(M.VERSION),
    "created = " .. q(created or os.date("!%Y-%m-%dT%H:%M:%SZ")),
    "",
  }, "\n")
end

return M
