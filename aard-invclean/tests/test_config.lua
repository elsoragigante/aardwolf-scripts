-- invclean.config: defaults, apply, override file.
local T = require("testlib")
local config = require("invclean.config")

T.test("defaults", function(c)
  c.eq(config.keyWarnDays, 3)
  c.eq(config.packageName, "aard-invclean")
  c.eq(config.TYPES.keyWarnDays, "number")
end)

T.test("apply: known keys, unknown keys, wrong types", function(c)
  local cfg = { keyWarnDays = 3, timeout = 5 }
  local w = config.apply(cfg, { keyWarnDays = 5, bogus = 1, timeout = "x" })
  c.eq(cfg.keyWarnDays, 5)
  c.eq(cfg.timeout, 5)
  c.eq(w, { "unknown setting 'bogus' ignored", "setting 'timeout' must be a number, got string; ignored" })
end)

T.test("readOverrideFile: return table, globals, missing, broken", function(c)
  local dir = T.root .. "/build/test-config"
  os.execute('mkdir -p "' .. dir .. '"')
  local function write(name, s)
    local f = assert(io.open(dir .. "/" .. name, "w"))
    f:write(s)
    f:close()
    return dir .. "/" .. name
  end
  c.eq(config.readOverrideFile(write("a.lua", "return { keyWarnDays = 7 }")), { keyWarnDays = 7 })
  c.eq(config.readOverrideFile(write("b.lua", "keyWarnDays = 2")), { keyWarnDays = 2 })
  c.eq(config.readOverrideFile(dir .. "/missing.lua"), nil)
  local v, err = config.readOverrideFile(write("c.lua", "return {"))
  c.eq(v, nil)
  c.truthy(err, "syntax error reported")
  local v2, err2 = config.readOverrideFile(write("d.lua", "os.exit(1)"))
  c.eq(v2, nil)
  c.truthy(err2, "no functions reachable")
end)
