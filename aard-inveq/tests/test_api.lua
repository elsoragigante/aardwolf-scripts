-- inveq.api: the public read-only API (docs/api.md). Pure tests with an
-- injected scan, then the built package script through tests/fakemudlet.lua.
local T = require("testlib")
local api = require("inveq.api")
local analyze = require("inveq.analyze")
local scanfixture = require("scanfixture")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local mock = require("mock")
local wearable = require("inveq.wearable")
local itemdata = require("inveq.itemdata")

local PROMPT = mock.PROMPT

local function idList(list)
  local out = {}
  for i, x in ipairs(list) do out[i] = x.id end
  return out
end

-- Every id eqcheck's analysis names, in report order.
local function analysisIds(a)
  local up, empty = {}, {}
  for _, u in ipairs(a.upgrades) do
    for _, id in ipairs(u.item.ids) do up[#up + 1] = id end
  end
  for _, e in ipairs(a.empties) do
    for _, cand in ipairs(e.candidates) do
      for _, id in ipairs(cand.ids) do empty[#empty + 1] = id end
    end
  end
  return up, empty
end

-- Deps for api.new with a scan we finish by hand.
local function fakeDeps(over)
  local d = { busy = false, scans = 0, timers = {}, now = 1000, stopped = 0 }
  d.isBusy = function() return d.busy end
  d.scan = function(onDone)
    if d.running then return false, "a scan is already running" end
    d.scans = d.scans + 1
    d.running = onDone
    return true
  end
  d.stop = function()
    d.stopped = d.stopped + 1
    local cb = d.running
    d.running = nil
    if cb then cb({ status = "stopped", errors = {} }) end
  end
  d.finish = function(result)
    local cb = d.running
    d.running = nil
    cb(result)
  end
  d.analyze = function(r) return analyze.analyze(r, {}) end
  d.timer = function(seconds, fn)
    local t = { seconds = seconds, fn = fn }
    d.timers[#d.timers + 1] = t
    return t
  end
  d.cancelTimer = function(t) t.cancelled = true end
  d.clock = function() return d.now end
  d.nowFn = function() return 1234567 end
  for k, v in pairs(over or {}) do d[k] = v end
  return d
end

local function newApi(d)
  return api.new{ isBusy = d.isBusy, scan = d.scan, stop = d.stop, analyze = d.analyze,
    timer = d.timer, cancelTimer = d.cancelTimer, clock = d.clock, now = d.nowFn }
end

T.test("api.candidates: the fixture analysis, every id of eqcheck's lists", function(c)
  local a = analyze.analyze(scanfixture.build{ offhandFree = true }, {})
  local up, empty, unchecked, skipped = api.candidates(a)
  c.eq(skipped, {})
  local wantUp, wantEmpty = analysisIds(a)
  c.eq(idList(up), wantUp)
  c.eq(idList(empty), wantEmpty)
  c.eq(idList(up), { 4000199195 })
  c.eq(up[1].slot, "body")
  c.eq(up[1].score, 35)
  c.eq(up[1].wornScore, 10)
  c.eq(up[1].diff, 25)
  c.eq(idList(empty), { 4000257236, 3997755035, 3998886115 })
  c.eq(empty[1].slot, "second")
  c.eq(empty[1].slots, { "second" })
  c.eq(empty[1].score, 122)
  c.eq(unchecked, { "shield", "hold", "above" })
  for _, e in ipairs(up) do c.eq(type(e.id), "number", "ids are numbers") end
  for _, e in ipairs(empty) do c.eq(type(e.id), "number", "ids are numbers") end
end)

T.test("api.candidates: merged duplicates list every id", function(c)
  local a = { upgrades = {}, unchecked = {}, empties = { { flag = "wield", slots = { "second" }, from = "wielded",
    status = "ok", candidates = { { id = 4001808540, ids = { 4001808540, 4002362004 }, count = 2,
      name = "a long sword", level = 10, score = 24 } } } } }
  local _, empty = api.candidates(a)
  c.eq(idList(empty), { 4001808540, 4002362004 })
  c.eq(empty[2].slot, "second")
  c.eq(empty[2].level, 10)
end)

T.test("getCandidates: callback once with the analysis of the scan", function(c)
  local d = fakeDeps()
  local s = newApi(d)
  c.eq(s.public.version, 1)
  local calls = {}
  c.eq(s.public.getCandidates({}, function(r) calls[#calls + 1] = r end), true)
  c.eq(#calls, 0, "not before the scan ends")
  c.eq(#d.timers, 1, "a watchdog")
  c.eq(d.timers[1].seconds, 60)
  d.finish(scanfixture.build{ offhandFree = true })
  c.eq(#calls, 1)
  local r = calls[1]
  c.eq(r.ok, true)
  c.eq(r.error, nil)
  c.eq(idList(r.upgrades), { 4000199195 })
  c.eq(idList(r.emptySlot), { 4000257236, 3997755035, 3998886115 })
  c.eq(r.unchecked, { "shield", "hold", "above" })
  c.eq(r.skipped, {})
  c.eq(r.time, 1234567)
  c.eq(d.timers[1].cancelled, true, "watchdog cancelled")
  d.timers[1].fn()   -- a late watchdog does nothing
  c.eq(#calls, 1)
end)

T.test("getCandidates: busy -> error busy, at once, no scan", function(c)
  local d = fakeDeps{ busy = true }
  local s = newApi(d)
  local calls = {}
  s.public.getCandidates(nil, function(r) calls[#calls + 1] = r end)
  c.eq(#calls, 1)
  c.eq(calls[1].ok, false)
  c.eq(calls[1].error, "busy")
  c.eq(calls[1].upgrades, {})
  c.eq(d.scans, 0)
  c.eq(s.public.isBusy(), true)
end)

T.test("getCandidates: a second call while the first scans is busy", function(c)
  local d = fakeDeps()
  local s = newApi(d)
  local calls = {}
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  d.busy = true
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(#calls, 1)
  c.eq(calls[1].error, "busy")
  d.finish(scanfixture.build())
  c.eq(#calls, 2)
  c.eq(calls[2].ok, true)
end)

T.test("getCandidates: scan timeout / failure / stop still call back once", function(c)
  local d = fakeDeps()
  local s = newApi(d)
  local calls = {}
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  d.finish({ status = "failed", errors = { "eqdata: timeout" } })
  c.eq(#calls, 1)
  c.eq(calls[1].ok, false)
  c.eq(calls[1].error, "timeout")
  c.eq(calls[1].detail, "eqdata: timeout")
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  d.finish({ status = "failed", errors = { "wearable: no slots parsed" } })
  c.eq(calls[2].error, "scan failed")
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  d.stop()
  c.eq(calls[3].error, "stopped")
  c.eq(#calls, 3)
end)

T.test("getCandidates: the watchdog answers timeout once and stops the scan", function(c)
  local d = fakeDeps()
  local s = newApi(d)
  local calls = {}
  s.public.getCandidates({ timeout = 5 }, function(r) calls[#calls + 1] = r end)
  c.eq(d.timers[1].seconds, 5)
  d.timers[1].fn()
  c.eq(#calls, 1)
  c.eq(calls[1].error, "timeout")
  c.eq(d.stopped, 1, "the api's own scan was stopped")
  c.eq(#calls, 1, "the stopped scan does not call back again")
end)

T.test("getCandidates: never throws; errors become results", function(c)
  local d = fakeDeps()
  d.scan = function() error("boom") end
  local s = newApi(d)
  local calls = {}
  local ok = pcall(s.public.getCandidates, {}, function(r) calls[#calls + 1] = r end)
  c.eq(ok, true)
  c.eq(#calls, 1)
  c.eq(calls[1].ok, false)
  c.truthy(string.find(calls[1].error, "^internal error: "), calls[1].error)
  -- analyze throwing
  local d2 = fakeDeps{ analyze = function() error("bad") end }
  local s2 = newApi(d2)
  s2.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  d2.finish(scanfixture.build())
  c.eq(#calls, 2)
  c.truthy(string.find(calls[2].error, "^internal error: "))
  -- a callback that throws does not escape
  local d3 = fakeDeps()
  local s3 = newApi(d3)
  s3.public.getCandidates({}, function() error("caller bug") end)
  c.eq(pcall(d3.finish, scanfixture.build()), true)
  -- no callback: nothing happens
  c.eq(s3.public.getCandidates({}), false)
  c.eq(d3.scans, 1)
  -- scan cannot start
  local d4 = fakeDeps{ scan = function() return false, "not loaded" end }
  local s4 = newApi(d4)
  s4.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(calls[3].error, "not ready: not loaded")
end)

T.test("getCandidates: maxAge reuses a fresh analysis, else scans", function(c)
  local d = fakeDeps()
  local s = newApi(d)
  local calls = {}
  s:remember(analyze.analyze(scanfixture.build{ offhandFree = true }, {}), {})
  d.now = 1030
  s.public.getCandidates({ maxAge = 60 }, function(r) calls[#calls + 1] = r end)
  c.eq(#calls, 1)
  c.eq(d.scans, 0)
  c.eq(idList(calls[1].emptySlot), { 4000257236, 3997755035, 3998886115 })
  s.public.getCandidates({ maxAge = 10 }, function(r) calls[#calls + 1] = r end)
  c.eq(d.scans, 1, "too old: a scan")
  d.finish(scanfixture.build())
  s.public.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(d.scans, 2, "no maxAge: always a scan")
end)

---------------------------------------------------------------------------
-- The built package script.

local function responses()
  local r = {
    wearable = T.fixture("wearable.txt") .. "\n" .. PROMPT,
    eqdata = T.fixture("eqdata.txt") .. "\n" .. PROMPT,
    invdata = T.fixture("invdata.txt") .. "\n" .. PROMPT,
  }
  local wear = wearable.parse(T.fixture("wearable.txt"))
  local eq = itemdata.parseEqdata(T.fixture("eqdata.txt"), wear)
  for slot, item in pairs(eq.bySlot) do
    r["compare " .. slot .. " wearable"] = mock.noneBlock(item)
  end
  for slot, file in pairs(scanfixture.REAL) do
    local text = T.fixture(file)
    if not string.find(text, "%[%d+/%d+hp") then text = text .. "\n" .. PROMPT end
    r["compare " .. slot .. " wearable"] = text
  end
  return r
end

local home = T.root .. "/build/test-home-api"
os.execute('rm -rf "' .. home .. '"')
local script = packager.script(T.root, "test")

local function fresh()
  local fm = fakemudlet.new{ home = home, responses = responses() }
  fm:load(script)
  return fm
end

T.test("glue: inveq.api is published with version 1", function(c)
  local fm = fresh()
  local a = fm.env.inveq.api
  c.eq(a.version, 1)
  c.eq(type(a.getCandidates), "function")
  c.eq(type(a.isBusy), "function")
  c.eq(a.isBusy(), false)
end)

T.test("glue: getCandidates = eqcheck's lists, same commands, no report printed", function(c)
  local fm = fresh()
  fm:input("eqcheck")
  fm:run()
  local eqSent = fm.sent
  local eqAnalysis = fm.env.inveq.lastAnalysis
  local wantUp, wantEmpty = analysisIds(eqAnalysis)
  c.eq(wantEmpty, {}, "the fixture wears a shield: second is skipped")

  local fm2 = fresh()
  local echoedBefore = #fm2.echoed
  local calls = {}
  fm2.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(fm2.env.inveq.api.isBusy(), true, "busy while scanning")
  fm2:run()
  c.eq(#calls, 1)
  local r = calls[1]
  c.eq(r.ok, true)
  c.eq(idList(r.upgrades), wantUp)
  c.eq(idList(r.emptySlot), wantEmpty)
  c.eq(r.unchecked, analyze.uncheckedSlots(eqAnalysis))
  c.eq(r.skipped, { { slot = "second", reason = "shield" } })
  c.eq(fm2.sent, eqSent, "exactly the commands eqcheck sends")
  for _, cmd in ipairs(fm2.sent) do
    local readOnly = cmd == "wearable" or cmd == "eqdata" or cmd == "invdata"
      or string.find(cmd, "^compare %w+ wearable$") ~= nil
    c.truthy(readOnly, "read-only command: " .. cmd)
  end
  c.eq(#fm2.echoed, echoedBefore, "nothing printed: no report, no 'scanning' line")
  c.eq(fm2.env.inveq.api.isBusy(), false)
  c.eq(fm2.lostEcho, nil)
end)

T.test("glue: busy while eqcheck runs; eqcheck still prints its report", function(c)
  local fm = fresh()
  fm:input("eqcheck")
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(#calls, 1)
  c.eq(calls[1].error, "busy")
  fm:run()
  c.eq(#calls, 1, "exactly once")
  c.truthy(string.find(table.concat(fm.echoed), "Empty slots", 1, true), "eqcheck report printed")
end)

T.test("glue: eqcheck refuses while the api scans; recording counts as busy", function(c)
  local fm = fresh()
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm:input("eqcheck")
  c.truthy(string.find(table.concat(fm.echoed), "a scan is already running", 1, true))
  fm:run()
  c.eq(#calls, 1)
  c.eq(calls[1].ok, true)
  local fm2 = fresh()
  fm2:input("inveq record score")
  fm2.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  c.eq(calls[2].error, "busy")
  fm2:run()
end)

T.test("glue: a missing reply ends in timeout, called back once; uninstall mid-scan calls back", function(c)
  local fm = fresh()
  fm.responses.eqdata = nil
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm:run()
  c.eq(#calls, 1)
  c.eq(calls[1].ok, false)
  c.eq(calls[1].error, "timeout")
  c.eq(fm:scriptTimers(), 0)
  local fm2 = fresh()
  fm2.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm2:run(0.5)
  fm2:uninstall("aard-inveq")
  c.eq(#calls, 2)
  c.eq(calls[2].error, "stopped")
  c.eq(fm2:scriptTimers(), 0)
  fm2:run()
  c.eq(#calls, 2)
end)

T.test("glue: maxAge reuses the last eqcheck without sending anything", function(c)
  local fm = fresh()
  fm:input("eqcheck")
  fm:run()
  local n = #fm.sent
  local calls = {}
  fm.env.inveq.api.getCandidates({ maxAge = 30 }, function(r) calls[#calls + 1] = r end)
  c.eq(#calls, 1)
  c.eq(#fm.sent, n, "nothing sent")
  c.eq(idList(calls[1].emptySlot), {})
  c.eq(calls[1].skipped, { { slot = "second", reason = "shield" } })
end)

-- Tag isolation: another package's tagged output must not be taken while
-- inveq has not asked for it (e.g. aard-invclean's invdata / keyring /
-- invdetails replies).
local OTHER = {
  PROMPT .. "{invdata}",
  "4001833296,K,a bright red ball,1,13,0,-1,-1",
  "{/invdata}",
  PROMPT,
  "{keyring}",
  "{/keyring}",
  PROMPT .. "{invdetails}",
  "{invheader}4001833296|1|13|0|0|0|0",
  "{/invdetails}",
  PROMPT,
  "{eqdata}",
  "{/eqdata}",
  PROMPT,
}

T.test("isolation: inveq ignores tags it did not request (idle)", function(c)
  local fm = fresh()
  for _, l in ipairs(OTHER) do fm:line(l) end
  for i, s in ipairs(fm.screen) do
    c.eq(s.deleted, false, "line kept: " .. OTHER[i])
    c.eq(s.shown, OTHER[i], "line not edited: " .. OTHER[i])
  end
  c.eq(fm.env.inveq.scanner:wantsLines(), false)
  c.eq(fm.sent, {})
end)

T.test("isolation: inveq's own scan is not disturbed by a tag before it asks", function(c)
  local fm = fresh()
  -- Another package's invdata block arrives just before inveq's scan.
  for i = 1, 3 do fm:line(OTHER[i]) end
  local calls = {}
  fm.env.inveq.api.getCandidates({}, function(r) calls[#calls + 1] = r end)
  fm:run()
  c.eq(calls[1].ok, true)
  c.eq(fm.screen[2].deleted, false)
end)
