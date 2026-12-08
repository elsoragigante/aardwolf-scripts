-- Build aard-invclean.mpackage.  Run from anywhere:
--   luajit aard-invclean/tools/build.lua
-- Writes:
--   aard-invclean/build/aard-invclean.mpackage   the installable package (zip)
--   aard-invclean/build/stage/                its contents: config.lua, aard-invclean.xml
-- Needs the `zip` command (present on macOS and most Linux systems).
local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = here .. "/?.lua;" .. package.path

local packager = require("packager")

local function run(cmd)
  local ok = os.execute(cmd)
  if ok ~= 0 and ok ~= true then error("command failed: " .. cmd) end
end

local function writeFile(path, s)
  local f = assert(io.open(path, "wb"), "cannot write " .. path)
  f:write(s)
  f:close()
end

local build = root .. "/build"
local stage = build .. "/stage"
local name = packager.PACKAGE
local out = build .. "/" .. name .. ".mpackage"

run('rm -rf "' .. stage .. '" "' .. out .. '"')
run('mkdir -p "' .. stage .. '"')

local script = packager.script(root)
assert(loadstring(script, "=" .. name), "the generated script does not compile")

writeFile(stage .. "/config.lua", packager.config())
writeFile(stage .. "/" .. name .. ".xml", packager.xml(script))

-- config.lua first, as Mudlet's own exporter does. -X: no extra file attributes.
run('cd "' .. stage .. '" && zip -q -X "../' .. name .. '.mpackage" config.lua "' .. name .. '.xml"')

print("built " .. out .. " (version " .. packager.VERSION .. ")")
