-- tools/packager.lua: the package parts.
local T = require("testlib")
local packager = require("packager")

T.test("version in one place; config.lua fields", function(c)
  c.eq(packager.PACKAGE, "aard-invclean")
  c.truthy(string.find(packager.VERSION, "^%d+%.%d+%.%d+$"), "semver")
  local cfg = packager.config(nil, "2026-12-07T00:00:00Z")
  c.truthy(string.find(cfg, 'mpackage = "aard-invclean"', 1, true), "mpackage")
  c.truthy(string.find(cfg, 'version = "' .. packager.VERSION .. '"', 1, true), "version")
end)

T.test("script embeds every module and compiles", function(c)
  local script = packager.script(T.root)
  c.truthy(loadstring(script), "compiles")
  for _, name in ipairs(packager.moduleNames(T.root)) do
    c.truthy(string.find(script, 'package.preload["invclean.' .. name .. '"]', 1, true), name)
  end
  c.truthy(string.find(script, 'version = "' .. packager.VERSION .. '"', 1, true), "version stamped")
  c.truthy(not string.find(script, "\n--@@PRELOADS@@", 1, true), "preload marker replaced")
  c.truthy(not string.find(script, "@@VERSION@@", 1, true), "version marker replaced")
  c.truthy(not string.find(script, 'require("inveq', 1, true), "no require across packages")
end)

T.test("package XML: one script item tagged with the package name; well-formed", function(c)
  local xml = packager.xml(packager.script(T.root))
  local _, n = string.gsub(xml, "<packageName>aard%-invclean</packageName>", "")
  c.eq(n, 2)
  c.truthy(string.find(xml, "<name>invclean</name>", 1, true), "script name")
  local path = T.root .. "/build/test-package.xml"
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
