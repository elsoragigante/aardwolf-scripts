-- Ported from aard-invclean 0.5.0 (tests/test_config.lua), Session C.
-- Setup change: invclean's settings are aard.config's (SPECS, same names and
-- defaults); the override file reader is the same function. Changed
-- expectations, marked: the package name, and the warning texts of
-- aard.config (a bad value keeps the default and says so).
local T = require("testlib")
local config = require("aard.config")

T.test("defaults", function(c)
  local d = config.defaults()
  c.eq(d.keyWarnDays, 3)
  c.eq(d.packageName, "aard-scripts", "Session C: the package")
  c.eq(config.SPECS.keyWarnDays.type, "number")
  -- every aard-invclean 0.5.0 setting, same name and default
  c.eq({ d.timeout, d.sendDelay, d.promptPattern, d.deepDelayMs, d.deepMax, d.actionDelayMs, d.cleanGear,
    d.cleanReview, d.inveqTimeoutSec, d.cleanSkipCandidates, d.gearLevelMargin },
    { 5, 0.25, "^%[%d+/%d+hp .-%] >", 150, 80, 300, true, true, 30, true, 0 })
  c.eq(d.verifyEvery, 1, "new: verify before every action")
  c.eq(require("aard.ic_config").actionTimeout, 3, "fixed, not a setting")
  c.eq(config.SPECS.actionTimeout, nil)
end)

T.test("apply: known keys, unknown keys, wrong types", function(c)
  local cfg = { keyWarnDays = 3, timeout = 5 }
  local w = config.apply(cfg, { keyWarnDays = 5, bogus = 1, timeout = "x" })
  c.eq(cfg.keyWarnDays, 5)
  c.eq(cfg.timeout, 5)
  -- Session C: aard.config's texts
  c.eq(w, { "unknown setting 'bogus' ignored",
    "setting 'timeout' must be a number, got string; using the default 5" })
  local w2 = config.apply(cfg, { verifyEvery = 2.5, invmonWithInvclean = true })
  c.eq(w2, { "setting 'verifyEvery' must be a whole number; using the default 1" },
    "the obsolete invmonWithInvclean is read without a warning")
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
