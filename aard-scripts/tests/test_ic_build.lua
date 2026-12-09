-- Ported from aard-invclean 0.5.0 (tests/test_build.lua), Session C. Setup
-- change: the modules are part of aard-scripts' one package (aard.ic_*);
-- the version and package checks are aard-scripts' (tests/test_build.lua).
local T = require("testlib")
local packager = require("packager")

T.test("version in one place; config.lua fields", function(c)
  c.eq(packager.PACKAGE, "aard-scripts")
  c.truthy(string.find(packager.VERSION, "^%d+%.%d+%.%d+$"), "semver")
  local cfg = packager.config(nil, "2026-12-07T00:00:00Z")
  c.truthy(string.find(cfg, 'mpackage = "aard-scripts"', 1, true), "mpackage")
  c.truthy(string.find(cfg, 'version = "' .. packager.VERSION .. '"', 1, true), "version")
end)

T.test("script embeds every invclean module and compiles", function(c)
  local script = packager.script(T.root)
  c.truthy(loadstring(script), "compiles")
  local n = 0
  for _, name in ipairs(packager.moduleNames(T.root)) do
    c.truthy(string.find(script, 'package.preload["aard.' .. name .. '"]', 1, true), name)
    if string.sub(name, 1, 3) == "ic_" or name == "ic" then n = n + 1 end
  end
  c.truthy(n >= 18, "the invclean modules are in it")
  c.truthy(not string.find(script, 'require("invclean', 1, true), "no require across packages")
  c.truthy(not string.find(script, 'require("inveq', 1, true), "no require across packages")
end)

T.test("package XML: one script item tagged with the package name; well-formed", function(c)
  local xml = packager.xml(packager.script(T.root))
  c.truthy(not string.find(xml, "<name>invclean</name>", 1, true), "no separate invclean script")
  local path = T.root .. "/build/test-ic-package.xml"
  os.execute('mkdir -p "' .. T.root .. '/build"')
  local f = assert(io.open(path, "wb"))
  f:write(xml)
  f:close()
  local has = os.execute("command -v xmllint >/dev/null 2>&1")
  if has == 0 or has == true then
    local ok = os.execute('xmllint --noout "' .. path .. '" 2>/dev/null')
    c.truthy(ok == 0 or ok == true, "xmllint")
  end
end)
