-- Ported from aard-invclean 0.5.0 (tests/test_rules.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.rules: the rules file (valid, missing -> template, syntax error,
-- wrong types), name matching with "pat:" patterns.
local T = require("testlib")
local rules = require("aard.ic_rules")

local dir = T.root .. "/build/test-rules"
os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')

local function write(name, s)
  local f = assert(io.open(dir .. "/" .. name, "w"))
  f:write(s)
  f:close()
  return dir .. "/" .. name
end

T.test("defaults", function(c)
  local r = rules.defaults()
  c.eq(r.gearPolicy, "review")
  c.eq(r.sellTypes, {})
  c.eq(r.protectNames, { "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus" })
  -- Why not "bus": names are substrings, and "bus" protects the loot skirts.
  c.eq(rules.matchName("a businesslike skirt", { "bus" }), "bus")
  c.eq(rules.matchName("a businesslike skirt", r.protectNames), nil)
  c.eq(rules.matchName("x|| A MAGIC SCHOOL BUS ||x", r.protectNames), "school bus")
  c.eq(r.protectedTypes, { 11, 13, 15, 16, 17, 18, 20, 21, 22, 23, 24, 25, 26, 27 })
  c.eq(r.consumableTypes, { 2, 3, 4, 8, 12, 14, 19 })
  c.eq(r.gearTypes, { 1, 5, 7 })
  c.eq(r.reviewTypes, { 6, 9, 10 })
  r.sellTypes[1] = 10
  c.eq(rules.defaults().sellTypes, {}, "fresh copy each time")
end)

T.test("valid file: lists, policy and overrides", function(c)
  local path = write("valid.lua", [[
return {
  protectNames = { "permit" },
  sellNames = { "skirt", "pat:^a smart" },
  disposeNames = { "ball" },
  sellTypes = { 10 },
  gearPolicy = "sell",
  gearTypes = { 5, 7 },
}]])
  local r, msg, warnings = rules.load(path)
  c.eq(msg, nil)
  c.eq(warnings, {})
  c.eq(r.protectNames, { "permit" })
  c.eq(r.sellNames, { "skirt", "pat:^a smart" })
  c.eq(r.sellTypes, { 10 })
  c.eq(r.gearPolicy, "sell")
  c.eq(r.gearTypes, { 5, 7 })
  c.eq(r.consumableTypes, { 2, 3, 4, 8, 12, 14, 19 }, "not overridden")
  local r2, msg2, w2 = rules.load(write("unknown.lua", "return { sellNames = {}, colour = 1 }"))
  c.eq(msg2, nil)
  c.eq(w2, { "unknown key 'colour' ignored" })
  c.eq(r2.protectNames, rules.defaults().protectNames, "missing keys keep the defaults")
end)

T.test("missing file: ensureFile writes the template, which loads as the defaults", function(c)
  local path = dir .. "/sub/rules.lua"
  local made
  c.eq(rules.ensureFile(path, function(d) made = d; os.execute('mkdir -p "' .. d .. '"') end), true)
  c.eq(made, dir .. "/sub")
  c.eq(rules.ensureFile(path), false, "existing file left alone")
  local r, msg = rules.load(path)
  c.eq(msg, nil)
  c.eq(r, rules.defaults())
  local text = T.root and io.open(path):read("*a")
  c.truthy(string.find(text, '"Pet Store Employee ID Card",', 1, true), "template names")
  local r2, msg2 = rules.load(dir .. "/nope.lua")
  c.eq(r2, rules.defaults())
  c.truthy(string.find(msg2, "not found", 1, true), "missing reported")
end)

T.test("syntax and runtime errors fall back to defaults with one line", function(c)
  local r, msg = rules.load(write("syntax.lua", "return { sellNames = { 'x' \n"))
  c.eq(r, rules.defaults())
  c.truthy(string.find(msg, "^rules.lua has an error, using defaults: "), msg)
  c.eq(string.find(msg, "\n"), nil, "one line")
  local r2, msg2 = rules.load(write("runtime.lua", "os.execute('echo hi') return {}"))
  c.eq(r2, rules.defaults())
  c.truthy(string.find(msg2, "^rules.lua failed to run, using defaults"), msg2)
  local r3, msg3 = rules.load(write("string.lua", "return 'hello'"))
  c.eq(r3, rules.defaults())
  c.truthy(string.find(msg3, "must return a table", 1, true), msg3)
end)

T.test("wrong value types fall back to defaults and say which", function(c)
  local cases = {
    { "return { sellNames = 'skirt' }", "sellNames must be a list of strings" },
    { "return { sellNames = { 1 } }", "sellNames[1] must be a non-empty string" },
    { "return { sellTypes = { 'Trash' } }", "sellTypes[1] must be a type number" },
    { "return { sellTypes = { 1.5 } }", "sellTypes[1] must be a type number" },
    { "return { sellTypes = { x = 10 } }", "sellTypes must be a list of type numbers" },
    { "return { gearPolicy = 'dispose' }", 'gearPolicy must be "review" or "sell"' },
    { "return { protectNames = { 'pat:[' } }", "protectNames[1] is not a valid Lua pattern" },
  }
  for i, case in ipairs(cases) do
    local r, msg = rules.load(write("bad" .. i .. ".lua", case[1]))
    c.eq(r, rules.defaults(), case[1])
    c.truthy(msg and string.find(msg, case[2], 1, true), case[1] .. " -> " .. tostring(msg))
    c.truthy(msg and string.find(msg, "using defaults", 1, true), "fallback said")
  end
  -- Globals instead of a returned table also work, as for config.lua.
  local r = rules.load(write("globals.lua", "sellTypes = { 10 }"))
  c.eq(r.sellTypes, { 10 })
end)

T.test("matchName: substring ignoring case, pat: is a Lua pattern", function(c)
  c.eq(rules.matchName("a Pet Store Employee ID Card", { "pet store employee id card" }), "pet store employee id card")
  c.eq(rules.matchName("Aylorian Academy portal", { "x", "PORTAL" }), "PORTAL")
  c.eq(rules.matchName("a fishing permit", { "permit." }), nil, "plain, not a pattern")
  c.eq(rules.matchName("a smart blouse", { "pat:^a smart" }), "pat:^a smart")
  c.eq(rules.matchName("A smart blouse", { "pat:^a smart" }), nil, "patterns keep case")
  c.eq(rules.matchName("x|| A MAGIC SCHOOL BUS ||x", { "bus" }), "bus")
  c.eq(rules.matchName("a key", { "pat:[" }), nil, "bad pattern never throws")
  c.eq(rules.matchName(nil, { "x" }), nil)
end)

T.test("summary lines", function(c)
  local lines = rules.summary(rules.defaults())
  c.eq(lines[2], "sellNames: none")
  c.eq(lines[4], "sellTypes: none; gearPolicy: review")
  c.truthy(string.find(lines[1], '"fishing permit"', 1, true), lines[1])
end)
