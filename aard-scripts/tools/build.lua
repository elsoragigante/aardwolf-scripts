-- Build aard-scripts.mpackage.  Run from anywhere:
--   luajit aard-scripts/tools/build.lua
--   luajit aard-scripts/tools/build.lua --version 0.3.0-beta.1
-- Writes:
--   aard-scripts/build/aard-scripts.mpackage   the installable package (zip)
--   aard-scripts/build/stage/                its contents: config.lua, aard-scripts.xml
-- With --version (or the environment variable AARD_BUILD_VERSION) the given
-- version is stamped into the script and config.lua and the file is named
-- aard-scripts-<version>.mpackage. Its plain part (0.3.0 of 0.3.0-beta.1)
-- must equal VERSION in tools/packager.lua; the source is never changed.
-- The installed package name (config.lua `mpackage`) stays "aard-scripts".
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

local function fail(msg)
  io.stderr:write("build.lua: " .. msg .. "\n")
  os.exit(1)
end

-- The version override: --version X, else AARD_BUILD_VERSION.
local override
local i = 1
while arg and arg[i] do
  if arg[i] == "--version" then
    override = arg[i + 1]
    if not override then fail("--version needs a value") end
    i = i + 2
  else
    fail("unknown argument: " .. arg[i])
  end
end
if not override then
  local env = os.getenv("AARD_BUILD_VERSION")
  if env and env ~= "" then override = env end
end

local version = packager.VERSION
local fileName = packager.PACKAGE
if override then
  local base, preOrErr, full = packager.parseVersion(override)
  if not base then fail(preOrErr) end
  if base ~= packager.VERSION then
    fail("version " .. full .. " does not match VERSION " .. packager.VERSION
      .. " in tools/packager.lua (only a -alpha.N/-beta.N/-rc.N suffix may be added)")
  end
  version = full
  fileName = packager.PACKAGE .. "-" .. full
end

local build = root .. "/build"
local stage = build .. "/stage"
local name = packager.PACKAGE
local out = build .. "/" .. fileName .. ".mpackage"

run('rm -rf "' .. stage .. '" "' .. out .. '"')
run('mkdir -p "' .. stage .. '"')

local script = packager.script(root, version)
assert(loadstring(script, "=" .. name), "the generated script does not compile")

writeFile(stage .. "/config.lua", packager.config(version))
writeFile(stage .. "/" .. name .. ".xml", packager.xml(script))

-- config.lua first, as Mudlet's own exporter does. -X: no extra file attributes.
run('cd "' .. stage .. '" && zip -q -X "../' .. fileName .. '.mpackage" config.lua "' .. name .. '.xml"')

print("built " .. out .. " (version " .. version .. ")")
