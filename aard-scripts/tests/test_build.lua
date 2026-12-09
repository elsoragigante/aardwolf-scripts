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
  c.eq(packager.VERSION, "0.3.1")
  local cfg = packager.config("0.1.0", "2026-12-08T00:00:00Z")
  c.truthy(string.find(cfg, 'mpackage = "aard-scripts"', 1, true))
  local xml = packager.xml("x < y")
  c.truthy(string.find(xml, "<packageName>aard-scripts</packageName>", 1, true))
  c.truthy(string.find(xml, "x &lt; y", 1, true))
end)

T.test("parseVersion: release tags and the build override", function(c)
  local b, p, f = packager.parseVersion("v0.3.0-beta.1")
  c.eq(b, "0.3.0"); c.eq(p, "beta.1"); c.eq(f, "0.3.0-beta.1")
  b, p, f = packager.parseVersion("1.0.0")
  c.eq(b, "1.0.0"); c.eq(p, nil); c.eq(f, "1.0.0")
  c.eq(select(2, packager.parseVersion("v0.3.0-rc.12")), "rc.12")
  c.eq(select(2, packager.parseVersion("0.3.0-alpha.2")), "alpha.2")
  for _, bad in ipairs({ "v0.3", "0.3.0-beta", "0.3.0-gamma.1", "0.3.0-beta.1x",
                         "vv0.3.0", "0.3.0 ", "", "x0.3.0" }) do
    c.eq(packager.parseVersion(bad), nil, bad)
  end
  c.eq(packager.parseVersion(nil), nil)
end)

T.test("a stamped version keeps the installed package name", function(c)
  local cfg = packager.config("0.3.0-beta.1", "2026-12-08T00:00:00Z")
  c.truthy(string.find(cfg, 'mpackage = "aard-scripts"', 1, true))
  c.truthy(string.find(cfg, 'version = "0.3.0-beta.1"', 1, true))
  local script = packager.script(T.root, "0.3.0-beta.1")
  c.truthy(string.find(script, 'version = "0.3.0-beta.1"', 1, true))
end)
