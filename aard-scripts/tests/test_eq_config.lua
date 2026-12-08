-- aard-inveq's inveq.config tests, ported onto aard.config (Session B):
-- the defaults are aard.config.defaults(); a bad value now keeps the default
-- with "using the default ..." (aard-scripts' rule) where inveq said "ignored".
local T = require("testlib")
local configmod = require("aard.config")
local config = configmod.defaults()
config.apply = configmod.apply
config.readOverrideFile = configmod.readOverrideFile

local dir = T.root .. "/build/test-config"
os.execute('mkdir -p "' .. dir .. '"')

local function write(name, text)
  local path = dir .. "/" .. name
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
  return path
end

T.test("defaults for eqcheck", function(c)
  c.eq(config.minDiff, 1)
  c.eq(config.maxPerSlot, 3)
  c.eq(config.maxEmpty, 3)
  c.eq(config.ignoreSlots, { "sleeping" })
  c.eq(config.deepTypes, { 1, 3, 4, 5, 6, 7 })
  c.eq(config.characterLevel, nil)
  c.eq(config.links, false)
end)

T.test("apply: known keys copied, unknown keys and wrong types reported", function(c)
  local cfg = { minDiff = 1, links = false }
  local w = config.apply(cfg, { minDiff = 5, links = "yes", colour = 1, characterLevel = 30 })
  c.eq(cfg, { minDiff = 5, links = false, characterLevel = 30 })
  c.eq(w, { "unknown setting 'colour' ignored", "setting 'links' must be a boolean, got string; using the default false" })
end)

T.test("readOverrideFile: returned table, globals, missing, syntax and runtime errors", function(c)
  c.eq(config.readOverrideFile(write("a.lua", "return { minDiff = 4, links = true }")),
    { minDiff = 4, links = true })
  c.eq(config.readOverrideFile(write("b.lua", "maxEmpty = 5\ncharacterLevel = 40\n")),
    { maxEmpty = 5, characterLevel = 40 })
  c.eq(config.readOverrideFile(dir .. "/missing.lua"), nil)
  local t, err = config.readOverrideFile(write("c.lua", "return {"))
  c.eq(t, nil)
  c.truthy(err and #err > 0, "syntax error message")
  t, err = config.readOverrideFile(write("d.lua", "os.execute('true')"))
  c.eq(t, nil)
  c.truthy(err and string.find(err, "os"), "no globals reachable: " .. tostring(err))
end)
