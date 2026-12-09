-- Session B: coexistence with the old aard-inveq, the one-time import of its
-- settings, and the `inveq` compatibility shim against the contract
-- aard-invclean 0.5.x relies on.
local T = require("testlib")
local EG = require("eqglue")
local configmod = require("aard.config")

local COEXIST = "[aard] aard-inveq is installed: uninstall it to use the built-in eqcheck; the old eqcheck keeps working"

local function occurrences(text, s)
  local n, from = 0, 1
  while true do
    local a, b = string.find(text, s, from, true)
    if not a then return n end
    n, from = n + 1, b + 1
  end
end

-- The old package's global, as aard-inveq 0.5.1 builds it (no _package).
local function oldInveq()
  local calls = 0
  return { version = "0.5.1", api = { version = 1, isBusy = function() return false end,
    getCandidates = function(_, cb) calls = calls + 1; cb({ ok = true, upgrades = {}, emptySlot = {},
      unchecked = {}, skipped = {}, warnings = {}, time = 0 }) return true end },
    teardown = function() end, calls = function() return calls end }
end

-- Session C setup change: the shim is published only while the OLD
-- aard-invclean is installed (its client), so the contract tests run with
-- its global present (invmon then stays off: the old executor stops on tags).
local OLD_IC = { globals = { invclean = { version = "0.5.0" } } }

---------------------------------------------------------------------------
-- Coexistence

T.test("old aard-inveq installed first: the eq module does not load, one line, nothing else changes", function(c)
  local old = oldInveq()
  local fm = EG.fresh("coexist1", { globals = { inveq = old } })
  c.eq(occurrences(EG.echoed(fm), COEXIST), 1, "one line")
  c.eq(fm.env.inveq, old, "the old global is untouched")
  c.eq(fm.env.aard.eq, nil, "no eq module")
  c.eq(fm.count(fm.aliases), 2, "only aard and invclean (Session C): the old eqcheck/inveq aliases answer")
  c.eq(fm:input("eqcheck"), false, "no eqcheck alias of ours")
  fm:input("aard record wearable")
  fm:input("aard level")
  fm:run()
  c.eq(fm.sent, {}, "nothing sent")
  c.eq(occurrences(EG.echoed(fm), COEXIST), 1, "still one line")
  -- The core still works.
  fm:input("aard status")
  c.truthy(EG.has(fm, "aard-scripts test"), "status")
  -- Our uninstall leaves the old global alone.
  fm:uninstall("aard-scripts")
  c.eq(fm.env.inveq, old)
end)

T.test("old aard-inveq loaded after us (profile load order): switched off at the next use", function(c)
  -- Session C setup change: the shim exists only while the old aard-invclean
  -- is installed, so it is here (its global set before the load).
  local fm = EG.fresh("coexist2", { globals = { invclean = { version = "0.5.0" } } })
  c.eq(fm.env.inveq._package, "aard-scripts", "our shim first")
  -- aard-inveq's script runs: inveq.teardown is not ours (the shim has
  -- none), then it replaces the global.
  c.eq(fm.env.inveq.teardown, nil, "no teardown for the old script to call")
  local old = oldInveq()
  fm.env.inveq = old
  fm:input("eqcheck")
  fm:input("eqcheck")
  fm:run()
  c.eq(fm.sent, {}, "nothing sent")
  c.eq(occurrences(EG.echoed(fm), COEXIST), 1, "one line")
  c.eq(fm.env.inveq, old)
  c.eq(fm.count(fm.aliases), 1, "our eqcheck/inveq aliases removed (invclean: the old one's)")
  c.eq(fm.env.aard.eq, nil)
end)

T.test("old aard-inveq absent: the module loads; the inveq shim only with the old aard-invclean", function(c)
  -- Session C: changed expectation (the shim is for the OLD aard-invclean only).
  local fm = EG.fresh("coexist3")
  c.eq(occurrences(EG.echoed(fm), COEXIST), 0)
  c.eq(rawget(fm.env, "inveq"), nil, "no shim")
  c.truthy(fm.env.aard.eq ~= nil, "eq module")
  c.eq(fm.count(fm.aliases), 4, "aard, eqcheck, inveq, invclean")
  local fm2 = EG.fresh("coexist3b", { globals = { invclean = { version = "0.5.0" } } })
  c.eq(fm2.env.inveq._package, "aard-scripts")
  c.eq(fm2.env.inveq.api.version, 1)
  c.eq(fm2.count(fm2.aliases), 3, "aard, eqcheck, inveq: the old invclean's alias answers")
end)

---------------------------------------------------------------------------
-- Config import

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

T.test("import: keys the new config lacks are adopted once, one line, the old file untouched", function(c)
  local oldText = "return { minDiff = 5, links = true, maxPerSlot = 'x', bogus = 1, levelHint = false }\n"
  local fm, home = EG.fresh("import1", { inveqConfig = oldText, config = "return { levelHint = true }\n" })
  local out = EG.echoed(fm)
  c.eq(occurrences(out, "imported from aard-inveq-data/config.lua: minDiff, links"), 1, "one line, which keys")
  c.truthy(EG.has(fm, "aard-inveq setting 'maxPerSlot' must be a number, got string; using the default 3"), "bad value")
  c.eq(fm.env.aard.config.minDiff, 5)
  c.eq(fm.env.aard.config.links, true)
  c.eq(fm.env.aard.config.maxPerSlot, 3)
  c.eq(fm.env.aard.config.levelHint, true, "the new config wins (levelHint not imported)")
  c.eq(readFile(home .. "/aard-inveq-data/config.lua"), oldText, "old file unchanged")
  c.truthy(readFile(home .. "/aard-scripts-data/inveq-import.lua"), "import kept")
  -- Load again: no line, same values, the old file is not read again.
  fm.echoed = {}
  local f = io.open(home .. "/aard-inveq-data/config.lua", "w")
  f:write("return { minDiff = 99, maxEmpty = 7 }\n")
  f:close()
  fm:load(EG.script())
  c.eq(occurrences(EG.echoed(fm), "imported from"), 0, "once")
  c.eq(fm.env.aard.config.minDiff, 5)
  c.eq(fm.env.aard.config.maxEmpty, 3)
  c.eq(readFile(home .. "/aard-inveq-data/config.lua"), "return { minDiff = 99, maxEmpty = 7 }\n", "never written")
end)

T.test("import: nothing to import, no old file, broken old file", function(c)
  local fm = EG.fresh("import2")
  c.eq(occurrences(EG.echoed(fm), "imported"), 0)
  local fm2 = EG.fresh("import3", { inveqConfig = "return {\n" })
  c.truthy(EG.has(fm2, "aard-inveq's config.lua did not load"), "warning")
  c.eq(fm2.env.aard.config.minDiff, 1)
  local fm3 = EG.fresh("import4", { inveqConfig = "return { minDiff = 4 }\n", config = "return { minDiff = 2 }\n" })
  c.eq(occurrences(EG.echoed(fm3), "imported"), 0, "every key already set")
  c.eq(fm3.env.aard.config.minDiff, 2)
end)

T.test("import (pure): the store text loads back to the same values", function(c)
  local dir = T.root .. "/build/test-import"
  os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')
  local old = dir .. "/old.lua"
  local f = io.open(old, "w")
  f:write('return { ignoreEmptySlots = { "second" }, deepTypes = { 5, 7 }, characterLevel = 30, minDiff = 2.5 }\n')
  f:close()
  local imported, msgs = configmod.importInveq({}, old, dir .. "/store.lua")
  c.eq(#msgs, 1)
  local again = configmod.importInveq({}, old, dir .. "/store.lua")
  c.eq(again, imported)
  c.eq(again.ignoreEmptySlots, { "second" })
  c.eq(again.minDiff, 2.5)
end)

---------------------------------------------------------------------------
-- The shim against aard-invclean's contract. aard-invclean's
-- Gear.inveqCandidates (aard-invclean/src/invclean/gear.lua) cannot be
-- required across packages; its rules are replicated here as written there:
-- version must be 1, getCandidates a function called through pcall with {}
-- and a callback; ok ~= true -> unavailable with the error as reason; ids
-- must be whole positive numbers below 1e15 (formatted %.0f); an id listed
-- twice keeps its first kind (upgrade before empty); isBusy through pcall.

local function idString(id)
  if type(id) ~= "number" or id ~= id or id < 1 or id ~= math.floor(id) or id >= 1e15 then return nil end
  return string.format("%.0f", id)
end

local function invcleanCandidates(api, callback)
  local done = false
  local function finish(info) if not done then done = true; callback(info) end end
  if type(api) ~= "table" then return finish({ available = false, reason = "not installed" }) end
  local okV, version = pcall(function() return api.version end)
  if not okV or version ~= 1 then return finish({ available = false, reason = "api version " .. tostring(version) }) end
  local ok, err = pcall(api.getCandidates, {}, function(result)
    if type(result) ~= "table" then return finish({ available = false, reason = "bad result" }) end
    if result.ok ~= true then return finish({ available = false, reason = tostring(result.error or "failed") }) end
    local byId, count = {}, 0
    local function add(e, kind)
      local id = idString(e.id)
      if not id or byId[id] then return end
      byId[id] = { kind = kind, slot = tostring(e.slot or "?"), score = tonumber(e.score),
        wornScore = tonumber(e.wornScore), diff = tonumber(e.diff) }
      count = count + 1
    end
    for _, e in ipairs(result.upgrades or {}) do add(e, "upgrade") end
    for _, e in ipairs(result.emptySlot or {}) do add(e, "empty") end
    local unchecked = {}
    for _, s in ipairs(result.unchecked or {}) do unchecked[#unchecked + 1] = tostring(s) end
    finish({ available = true, byId = byId, count = count, unchecked = unchecked, time = result.time })
  end)
  if not ok then finish({ available = false, reason = "error: " .. tostring(err) }) end
end

local function inveqBusy(api)
  local ok, busy = pcall(function() return api.version == 1 and api.isBusy() end)
  return ok and busy == true
end

T.test("shim contract: aard-invclean's client gets the upgrade, exactly once, never synchronously", function(c)
  local fm = EG.fresh("contract1", OLD_IC)
  local infos = {}
  invcleanCandidates(fm.env.inveq.api, function(info) infos[#infos + 1] = info end)
  c.eq(#infos, 0, "not before the run")
  c.eq(inveqBusy(fm.env.inveq.api), true, "busy while reading")
  fm:run()
  c.eq(#infos, 1)
  local info = infos[1]
  c.eq(info.available, true)
  c.eq(info.count, 1)
  c.eq(info.byId["4000199195"], { kind = "upgrade", slot = "body", score = 35, wornScore = 10, diff = 25 })
  c.eq(info.unchecked, { "above" })
  c.eq(type(info.time), "number")
  c.eq(inveqBusy(fm.env.inveq.api), false)
  -- Again: served from the analysis cache (zero commands), same answer.
  fm.sent = {}
  invcleanCandidates(fm.env.inveq.api, function(i) infos[#infos + 1] = i end)
  fm:run()
  c.eq(fm.sent, {})
  c.eq(infos[2].byId, info.byId)
end)

T.test("shim contract: offhand free: the three swords as empty-slot candidates; ids are Lua numbers", function(c)
  local fm = EG.fresh("contract2", { offhandFree = true, globals = OLD_IC.globals })
  local results = {}
  fm.env.inveq.api.getCandidates({}, function(r) results[#results + 1] = r end)
  fm:run()
  local r = results[1]
  c.eq(r.ok, true)
  local ids = {}
  for i, e in ipairs(r.emptySlot) do
    ids[i] = e.id
    c.eq(type(e.id), "number")
    c.eq(e.slot, "second")
    c.eq(e.slots, { "second" })
  end
  c.eq(ids, { 4000257236, 3997755035, 3998886115 })
  c.eq(r.upgrades[1].id, 4000199195)
  c.eq(r.unchecked, { "shield", "hold", "above" })
  c.eq(r.skipped, {})
  c.eq(r.warnings, {})
end)

T.test("shim contract: busy, timeout, maxAge", function(c)
  local fm = EG.fresh("contract3", OLD_IC)
  fm:input("eqcheck")
  local infos = {}
  invcleanCandidates(fm.env.inveq.api, function(i) infos[#infos + 1] = i end)
  c.eq(infos[1], { available = false, reason = "busy" }, "at once, while eqcheck runs")
  fm:run()
  c.eq(#infos, 1, "exactly once")
  -- maxAge: the last analysis without anything sent.
  fm.sent = {}
  local r
  fm.env.inveq.api.getCandidates({ maxAge = 5 }, function(x) r = x end)
  c.truthy(r and r.ok, "answered at once")
  c.eq(fm.sent, {})
  fm:run(fm.now + 10)
  r = nil
  fm.env.aard.config.minDiff = 2 -- new key: the next run must read
  fm.env.inveq.api.getCandidates({ maxAge = 5 }, function(x) r = x end)
  c.eq(r, nil, "too old: a run")
  fm:run()
  c.truthy(r and r.ok, "answered after the run")
  c.truthy(#fm.sent > 0, "the run read")
  -- A game that does not answer: timeout, once.
  local fm2 = EG.fresh("contract4", { responses = { wearable = false }, globals = OLD_IC.globals })
  local got = {}
  fm2.env.inveq.api.getCandidates({}, function(x) got[#got + 1] = x end)
  fm2:run()
  c.eq(#got, 1)
  c.eq(got[1].error, "timeout")
  c.eq(got[1].detail, "wearable: timeout")
end)
