local T = require("testlib")
local packager = require("packager")

T.test("the generated script compiles and carries every module", function(c)
  local script = packager.script(T.root, "9.9.9")
  c.truthy(loadstring(script, "=aard-scripts"), "compiles")
  for _, name in ipairs(packager.moduleNames(T.root)) do
    c.truthy(string.find(script, 'package.preload["aard.' .. name .. '"]', 1, true), name)
  end
  c.truthy(string.find(script, 'version = "9.9.9"', 1, true))
  c.eq(string.find(script, "@@VERSION@@", 1, true), nil, "no version marker left")
  c.eq(string.find(script, "--@@PRELOADS@@", 1, true), nil, "no preload marker left")
end)

T.test("package metadata: name, version only in packager.lua", function(c)
  c.eq(packager.PACKAGE, "aard-scripts")
  c.eq(packager.VERSION, "0.1.1")
  local cfg = packager.config("0.1.0", "2026-12-08T00:00:00Z")
  c.truthy(string.find(cfg, 'mpackage = "aard-scripts"', 1, true))
  local xml = packager.xml("x < y")
  c.truthy(string.find(xml, "<packageName>aard-scripts</packageName>", 1, true))
  c.truthy(string.find(xml, "x &lt; y", 1, true))
end)
