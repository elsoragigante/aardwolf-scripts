-- 0.5.1: the empty `second` (dual wield) slot is not suggested while a
-- shield is worn or an item is held (help dual wield, help shields);
-- ignoreEmptySlots; secondNeedsNoShield. The recorded character
-- (fixtures/eqdata.txt) wears a shield (wear location 23) and holds a potion (26).
local T = require("testlib")
local analyze = require("inveq.analyze")
local report = require("inveq.report")
local api = require("inveq.api")
local config = require("inveq.config")
local scanfixture = require("scanfixture")
local wearable = require("inveq.wearable")
local itemdata = require("inveq.itemdata")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local mock = require("mock")

local PROMPT = mock.PROMPT
local SWORDS = { 4000257236, 3997755035, 3998886115 }   -- compare_wielded's top three

-- The fixture scan without the given worn slots.
local function scanWithout(drop)
  local w = wearable.parse(T.fixture("wearable.txt"))
  local scan = scanfixture.build()
  scan.eqdata = itemdata.parseEqdata(scanfixture.eqdataText{ drop = drop }, w)
  local slots = {}
  for _, s in ipairs(scan.slots) do
    if scan.eqdata.bySlot[s] then slots[#slots + 1] = s else scan.compares[s] = nil end
  end
  scan.slots = slots
  return scan
end

local function secondEntry(a)
  for _, e in ipairs(a.empties) do
    for _, s in ipairs(e.slots) do if s == "second" then return e end end
  end
  return nil
end

local function ids(list)
  local out = {}
  for i, x in ipairs(list) do out[i] = x.id end
  return out
end

local function lines(scan, cfg)
  return report.plain(report.build(analyze.analyze(scan, cfg or {}), scan, nil, cfg or {}))
end

local function has(list, text)
  for _, l in ipairs(list) do if l == text then return true end end
  return false
end

T.test("the slot names come from the wearable table: shield, hold, second", function(c)
  local w = wearable.parse(T.fixture("wearable.txt"))
  c.eq(w.byFlag.shield, { "shield" })
  c.eq(w.byFlag.hold, { "hold" })
  c.eq(w.byFlag.wield, { "wielded", "second" })
  c.eq(analyze.offhandSlots(w), { second = true })
  local eq = scanfixture.build().eqdata
  c.eq(eq.bySlot.shield.id, 3885544001, "the fixture wears an Aylorian Shield")
  c.eq(eq.bySlot.hold.id, 3941411086, "and holds a potion")
  c.eq(eq.bySlot.second, nil)
end)

T.test("shield worn + second empty: no second candidates, skipped 'shield', the skip line", function(c)
  local scan = scanWithout({ "hold" })
  local a = analyze.analyze(scan, {})
  c.eq(secondEntry(a), nil)
  c.eq(a.skipped, { { slot = "second", reason = "shield" } })
  c.eq(analyze.uncheckedSlots(a), { "hold", "above" }, "second is not unchecked either")
  local l = lines(scan)
  c.truthy(has(l, "  second: skipped (a shield is worn; dual wield would remove it)"), "skip line")
  for _, x in ipairs(l) do
    c.eq(string.find(x, "ethereal blade", 1, true), nil, "no sword listed: " .. x)
  end
  -- The real fixture (shield and held item): the shield is named.
  c.eq(analyze.analyze(scanfixture.build(), {}).skipped, { { slot = "second", reason = "shield" } })
end)

T.test("held item + second empty: skipped 'held', its own line", function(c)
  local scan = scanWithout({ "shield" })
  local a = analyze.analyze(scan, {})
  c.eq(secondEntry(a), nil)
  c.eq(a.skipped, { { slot = "second", reason = "held" } })
  c.truthy(has(lines(scan), "  second: skipped (an item is held; dual wield would remove it)"), "held line")
end)

T.test("neither worn + second empty: candidates as before", function(c)
  local scan = scanfixture.build{ offhandFree = true }
  local a = analyze.analyze(scan, {})
  c.eq(a.skipped, {})
  c.eq(ids(secondEntry(a).candidates), SWORDS)
  local l = lines(scan)
  c.truthy(has(l, "  second (from compare wielded):"), "listed")
  c.truthy(has(l, "      an ethereal blade (lvl 24) (122)  4000257236"), "sword line")
end)

T.test("second occupied: nothing skipped, nothing changes", function(c)
  local scan = scanfixture.build()
  local blade = { id = 4000257236, slot = "second", wearloc = 25, name = "an ethereal blade", level = 24 }
  scan.eqdata.items[#scan.eqdata.items + 1] = blade
  scan.eqdata.bySlot.second = blade
  local a = analyze.analyze(scan, {})
  c.eq(a.skipped, {})
  c.eq(secondEntry(a), nil, "not empty, so no empty-slot entry")
  local before = analyze.analyze(scanfixture.build(), {})
  c.eq(a.upgrades, before.upgrades)
  c.eq(a.empties, before.empties)
  for _, x in ipairs(lines(scan)) do c.eq(string.find(x, "second", 1, true), nil, x) end
end)

T.test("ignoreEmptySlots { 'second' }: nothing printed, reason 'ignored', other slots as before", function(c)
  local scan = scanfixture.build{ offhandFree = true }
  local cfg = { ignoreEmptySlots = { "second" } }
  local a = analyze.analyze(scan, cfg)
  c.eq(secondEntry(a), nil)
  c.eq(a.skipped, { { slot = "second", reason = "ignored" } })
  local plainA = analyze.analyze(scan, {})
  c.eq(a.empties[1], plainA.empties[1], "medal unaffected")
  c.eq(a.unchecked, plainA.unchecked)
  for _, x in ipairs(lines(scan, cfg)) do c.eq(string.find(x, "second", 1, true), nil, "nothing about second: " .. x) end
  -- With a shield worn the user's setting wins: reason "ignored", no skip line.
  local real = scanfixture.build()
  c.eq(analyze.analyze(real, cfg).skipped, { { slot = "second", reason = "ignored" } })
  for _, x in ipairs(lines(real, cfg)) do c.eq(string.find(x, "second", 1, true), nil, x) end
  -- An unchecked slot can be ignored too.
  local b = analyze.analyze(real, { ignoreEmptySlots = { "above" } })
  c.eq(analyze.uncheckedSlots(b), {})
  c.eq(b.skipped, { { slot = "second", reason = "shield" }, { slot = "above", reason = "ignored" } })
  -- A bad value set at runtime is ignored, not an error.
  c.eq(analyze.analyze(real, { ignoreEmptySlots = "second" }).skipped, { { slot = "second", reason = "shield" } })
end)

T.test("ignoreEmptySlots in the settings file: a list of strings, else one warning", function(c)
  local function try(v)
    local cfg = { ignoreEmptySlots = {} }
    local w = config.apply(cfg, { ignoreEmptySlots = v })
    return cfg.ignoreEmptySlots, w
  end
  local v, w = try({ "second", "above" })
  c.eq(v, { "second", "above" })
  c.eq(w, {})
  for _, bad in ipairs({ { "second", 3 }, { slot = "second" }, { [1] = "a", [3] = "b" }, { true } }) do
    v, w = try(bad)
    c.eq(v, {}, "unchanged")
    c.eq(w, { "setting 'ignoreEmptySlots' must be a list of slot names (strings); ignored" })
  end
  v, w = try("second")
  c.eq(v, {})
  c.eq(w, { "setting 'ignoreEmptySlots' must be a table, got string; ignored" })
  c.eq(config.ignoreEmptySlots, {}, "default")
  c.eq(config.secondNeedsNoShield, false, "default")
  local cfg = {}
  c.eq(config.apply(cfg, { secondNeedsNoShield = true }), {})
  c.eq(cfg.secondNeedsNoShield, true)
end)

T.test("secondNeedsNoShield = true: the shield no longer blocks; a held item still does", function(c)
  local cfg = { secondNeedsNoShield = true }
  local shieldOnly = scanWithout({ "hold" })
  local a = analyze.analyze(shieldOnly, cfg)
  c.eq(a.skipped, {})
  c.eq(ids(secondEntry(a).candidates), SWORDS)
  c.truthy(has(lines(shieldOnly, cfg), "  second (from compare wielded):"), "listed again")
  c.eq(analyze.analyze(scanfixture.build(), cfg).skipped, { { slot = "second", reason = "held" } })
end)

T.test("api: skipped in the result, emptySlot without the skipped slot", function(c)
  local a = analyze.analyze(scanfixture.build(), {})
  local up, empty, unchecked, skipped = api.candidates(a)
  c.eq(empty, {})
  c.eq(skipped, { { slot = "second", reason = "shield" } })
  c.eq(ids(up), { 4000199195 })
  c.eq(unchecked, { "above" })
  local r = api.success(analyze.analyze(scanfixture.build{ offhandFree = true }, { ignoreEmptySlots = { "second" } }), 1)
  c.eq(r.emptySlot, {})
  c.eq(r.skipped, { { slot = "second", reason = "ignored" } })
  c.eq(api.failure("busy", 1).skipped, {})
end)

T.test("help text: the dual wield rule and what is not checked", function(c)
  local text = table.concat(report.HELP, "\n")
  c.truthy(string.find(text, "while a shield is\n  worn or an item is held", 1, true), "rule")
  c.truthy(string.find(text, "half of the first or less", 1, true), "weight")
  c.truthy(string.find(text, "dual wield skill", 1, true), "skill")
  c.truthy(string.find(text, 'ignoreEmptySlots = { "second" }', 1, true), "setting")
end)

---------------------------------------------------------------------------
-- The built package script.

local function responses(eqdataText)
  local r = {
    wearable = T.fixture("wearable.txt") .. "\n" .. PROMPT,
    eqdata = eqdataText .. "\n" .. PROMPT,
    invdata = T.fixture("invdata.txt") .. "\n" .. PROMPT,
  }
  local wear = wearable.parse(T.fixture("wearable.txt"))
  local eq = itemdata.parseEqdata(eqdataText, wear)
  for slot, item in pairs(eq.bySlot) do r["compare " .. slot .. " wearable"] = mock.noneBlock(item) end
  for slot, file in pairs(scanfixture.REAL) do
    local text = T.fixture(file)
    if not string.find(text, "%[%d+/%d+hp") then text = text .. "\n" .. PROMPT end
    r["compare " .. slot .. " wearable"] = text
  end
  return r
end

local function freshEq(eqdataText, settings)
  local home = T.root .. "/build/test-home-dual"
  os.execute('rm -rf "' .. home .. '" && mkdir -p "' .. home .. '/aard-inveq-data"')
  if settings then
    local f = assert(io.open(home .. "/aard-inveq-data/config.lua", "w"))
    f:write(settings)
    f:close()
  end
  local fm = fakemudlet.new{ home = home, responses = responses(eqdataText) }
  fm:load(packager.script(T.root, "test"))
  return fm
end

T.test("glue: eqcheck prints the skip line; the api reports it, once", function(c)
  local fm = freshEq(T.fixture("eqdata.txt"))
  fm:input("eqcheck")
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), "  second: skipped (a shield is worn; dual wield would remove it)\n", 1, true))
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm:run()
  c.eq(#calls, 1)
  c.eq(calls[1].emptySlot, {})
  c.eq(calls[1].skipped, { { slot = "second", reason = "shield" } })
end)

T.test("glue: settings file with ignoreEmptySlots / secondNeedsNoShield", function(c)
  local noHold = scanfixture.eqdataText{ drop = { "hold" } }
  local fm = freshEq(noHold, 'return { secondNeedsNoShield = true }\n')
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm:run()
  c.eq(ids(calls[1].emptySlot), SWORDS, "guardian: candidates again")
  c.eq(calls[1].skipped, {})
  local fm2 = freshEq(noHold, 'return { secondNeedsNoShield = true, ignoreEmptySlots = { "second" } }\n')
  fm2:input("eqcheck")
  fm2:run()
  local out = table.concat(fm2.echoed)
  c.eq(string.find(out, "second", 1, true), nil, "nothing printed about second")
  fm2.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm2:run()
  c.eq(calls[2].skipped, { { slot = "second", reason = "ignored" } })
  local fm3 = freshEq(noHold, 'return { ignoreEmptySlots = { 2 } }\n')
  c.truthy(string.find(table.concat(fm3.echoed),
    "setting 'ignoreEmptySlots' must be a list of slot names (strings); ignored", 1, true), "warning")
  c.eq(fm3.env.inveq.config.ignoreEmptySlots, {})
end)
