-- Ported from aard-invclean 0.5.0 (tests/test_inveq.lua), Session C.
-- Setup change: the stub inveq.api (tests/ic_inveqworld.lua) stands in for
-- the built-in eqcheck's in-process API (aard.ic's eqFn) instead of the
-- `inveq` global; the package is aard-scripts (tests/icglue.lua: invmon on,
-- data in aard-scripts-data). Expectations unchanged unless marked. The
-- built-in eqcheck itself answering invclean: test_ic_eq.lua.
-- 0.5.0: the optional hook to aard-inveq (GEAR-CANDIDATE). Built from
-- fixture 15 (the user's real eqcheck: three long swords for the empty
-- `second` slot, `above` not checked) and a stub inveq.api; the inventory is
-- fixture 04's rows plus those swords (tests/inveqworld.lua).
local T = require("testlib")
local gear = require("aard.ic_gear")
local classify = require("aard.ic_classify")
local actions = require("aard.ic_actions")
local plan = require("aard.ic_plan")
local IW = require("ic_inveqworld")
local FD = require("ic_fixturedata")

local SWORDS = IW.SWORDS

local function ids(list)
  local out = {}
  for i, t in ipairs(list) do out[i] = t.id end
  return out
end

local function idSet(list)
  local s = {}
  for _, t in ipairs(list) do s[t.id] = true end
  return s
end

local function info()
  return gear.convert(IW.apiResult())
end

local function plainLines(lines)
  local out = {}
  for _, segs in ipairs(lines) do
    local parts = {}
    for _, sg in ipairs(segs) do parts[#parts + 1] = sg.text end
    out[#out + 1] = table.concat(parts)
  end
  return out
end

local function slice(list, from, to)
  local out = {}
  for i = from, to do out[#out + 1] = list[i] end
  return out
end

local function indexOf(list, text)
  for i, l in ipairs(list) do if l == text then return i end end
  return nil
end

-- Fake timers for gear.inveqCandidates.
local function timers()
  local t = { list = {} }
  t.timer = function(seconds, fn)
    local h = { seconds = seconds, fn = fn }
    t.list[#t.list + 1] = h
    return h
  end
  t.cancelTimer = function(h) h.cancelled = true end
  return t
end

---------------------------------------------------------------------------
-- Fixture 15 and the stub.

T.test("fixture 15: eqcheck names three long swords for the empty second slot, above unchecked", function(c)
  local f = IW.fixture15()
  c.eq(f.second, { 4002259091, 4001808540, 4002362004 })
  c.eq(f.unchecked, { "above" })
  local r = IW.apiResult()
  c.eq(ids(r.emptySlot), SWORDS)
  c.eq(r.upgrades, {})
end)

---------------------------------------------------------------------------
-- invclean.gear

T.test("gear.inveqCandidates: available, ids by digit string, unchecked kept", function(c)
  local tm = timers()
  local got = {}
  gear.inveqCandidates({ api = IW.stubApi("ok"), timer = tm.timer, cancelTimer = tm.cancelTimer },
    function(i) got[#got + 1] = i end)
  c.eq(#got, 1)
  local i = got[1]
  c.eq(i.available, true)
  c.eq(i.count, 3)
  c.eq(i.unchecked, { "above" })
  c.eq(i.byId["4002259091"].kind, "empty")
  c.eq(i.byId["4002259091"].slot, "second")
  c.eq(i.byId["4001808540"].score, 24)
  c.eq(#tm.list, 0, "answered at once: no timer")
end)

T.test("gear.inveqCandidates: absent, wrong version, throwing, failing -> unavailable, once", function(c)
  local cases = {
    { api = nil, reason = "not installed" },
    { api = "x", reason = "not installed" },
    { api = IW.stubApi("v2"), reason = "api version 2" },
    { api = {}, reason = "api version nil" },
    { api = { version = 1 }, reason = "no getCandidates" },
    { api = IW.stubApi("fail"), reason = "busy" },
  }
  for _, k in ipairs(cases) do
    local got = {}
    gear.inveqCandidates({ api = k.api, timer = timers().timer }, function(i) got[#got + 1] = i end)
    c.eq(#got, 1, k.reason)
    c.eq(got[1].available, false, k.reason)
    c.eq(got[1].reason, k.reason)
  end
  local got = {}
  gear.inveqCandidates({ api = IW.stubApi("error"), timer = timers().timer }, function(i) got[#got + 1] = i end)
  c.eq(#got, 1)
  c.truthy(string.find(got[1].reason, "^error: .*boom in inveq"), got[1].reason)
  -- A version field that throws when read.
  local evil = setmetatable({}, { __index = function() error("no") end })
  got = {}
  gear.inveqCandidates({ api = evil, timer = timers().timer }, function(i) got[#got + 1] = i end)
  c.eq(got[1].reason, "api version unreadable")
end)

T.test("gear.inveqCandidates: timeout after 30 s by default; a late answer is ignored", function(c)
  local tm = timers()
  local api = IW.stubApi("defer")
  local got = {}
  gear.inveqCandidates({ api = api, timer = tm.timer, cancelTimer = tm.cancelTimer },
    function(i) got[#got + 1] = i end)
  c.eq(#got, 0)
  c.eq(tm.list[1].seconds, 30)
  tm.list[1].fn()
  c.eq(#got, 1)
  c.eq(got[1].reason, "timeout")
  api.answer()
  c.eq(#got, 1, "exactly once")
  -- An answer in time cancels the timer; cancel() suppresses the callback.
  local tm2 = timers()
  local api2 = IW.stubApi("defer")
  gear.inveqCandidates({ api = api2, timer = tm2.timer, cancelTimer = tm2.cancelTimer, timeout = 5 },
    function(i) got[#got + 1] = i end)
  c.eq(tm2.list[1].seconds, 5)
  api2.answer()
  c.eq(tm2.list[1].cancelled, true)
  c.eq(got[2].available, true)
  local api3 = IW.stubApi("defer")
  local h = gear.inveqCandidates({ api = api3, timer = timers().timer }, function(i) got[#got + 1] = i end)
  h.cancel()
  api3.answer()
  c.eq(#got, 2, "cancelled: never called back")
end)

T.test("gear.convert: bad ids ignored, upgrade wins over empty, describe", function(c)
  local i = gear.convert({ ok = true,
    upgrades = { { id = 4000199195, slot = "body", score = 35, wornScore = 10, diff = 25 } },
    emptySlot = { { id = 4000199195, slot = "second", score = 35 }, { id = -1, slot = "x" },
      { id = "12ab", slot = "x" }, { id = 1.5, slot = "x" }, "junk" },
    unchecked = { "above" } })
  c.eq(i.count, 1)
  c.eq(i.byId["4000199195"].kind, "upgrade")
  c.eq(gear.describe(i.byId["4000199195"]), "upgrade for body (+25)")
  c.eq(gear.describe({ kind = "empty", slot = "second" }), "fills empty second")
  c.eq(gear.convert(nil).available, false)
  c.eq(gear.convert({ ok = false }).reason, "failed")
  c.eq(gear.inveqBusy(nil), false)
  local api = IW.stubApi("ok")
  api.busy = true
  c.eq(gear.inveqBusy(api), true)
  c.eq(gear.inveqBusy(IW.stubApi("v2")), false)
  c.eq(gear.inveqBusy({ version = 1, isBusy = function() error("x") end }), false)
end)

---------------------------------------------------------------------------
-- Classification and clean.

T.test("classify: the swords become GEAR-CANDIDATE; without the list they are GEAR", function(c)
  local s = IW.scan()
  local ctx = IW.ctx({ candidates = info().byId })
  local plain = IW.ctx()
  for _, id in ipairs(SWORDS) do
    local row = FD.row(s.inventory, id)
    local v = actions.verdict(row, ctx.lookup(row), ctx)
    c.eq(v.category, "GEAR-CANDIDATE", tostring(id))
    c.eq(v.reason, "fills empty second")
    c.eq(actions.verdict(row, plain.lookup(row), plain).category, "GEAR", "no inveq: GEAR")
  end
  -- Everything else classifies exactly as without the list.
  for _, row in ipairs(s.inventory) do
    if not idSet({ { id = SWORDS[1] }, { id = SWORDS[2] }, { id = SWORDS[3] } })[row.id] then
      c.eq(actions.verdict(row, ctx.lookup(row), ctx), actions.verdict(row, plain.lookup(row), plain), row.name)
    end
  end
end)

T.test("classify: KEPT/PROTECTED/CONSUMABLE and a manual mark come first; nosell/rules/refusal do not", function(c)
  local cand = { ["4100000001"] = { kind = "upgrade", slot = "body", diff = 25, score = 35 } }
  local function row(flags, typ, name, unique)
    return { id = 4100000001, flags = flags or {}, name = name or "a thing", level = 10, type = typ or 7, unique = unique or 0 }
  end
  local rules = IW.rules()
  rules.sellNames = { "thing" }
  rules.disposeNames = { "thing" }
  local d = { value = 10, flagSet = {} }
  local function cat(item, details, marks)
    return classify.classify(item, details, rules, { candidates = cand, marks = marks }).category
  end
  c.eq(cat(row({ K = true }), d), "KEPT")
  c.eq(cat(row(nil, 11), d), "PROTECTED")
  c.eq(cat(row(nil, nil, nil, 1), d), "PROTECTED")
  c.eq(cat(row(nil, 8), d), "CONSUMABLE")
  c.eq(cat(row(), nil), "UNKNOWN")
  c.eq(cat(row(), { value = 10, owner = "Bob", flagSet = {} }), "OWNED")
  c.eq(cat(row(), d, { ["4100000001"] = { kind = "dispose", reason = "user" } }), "MARKED")
  c.eq(cat(row(), { value = 0, flagSet = {} }), "GEAR-CANDIDATE", "value 0 is not auto-marked")
  c.eq(cat(row(), { value = 10, flagSet = { nosell = true } }), "GEAR-CANDIDATE", "nosell")
  c.eq(cat(row(), d), "GEAR-CANDIDATE", "sellNames / disposeNames")
  c.eq(cat(row(), d, { ["4100000001"] = { kind = "refused", keeper = "Xena" } }), "GEAR-CANDIDATE", "refusal")
  c.eq(classify.classify(row(), d, rules, { candidates = cand }).reason, "upgrade for body (+25)")
end)

local function prepare(opts, candidates)
  local s = IW.scan()
  return actions.prepare("clean", s, IW.ctx({ candidates = candidates }), 100, opts)
end

T.test("clean: the three swords are excluded and listed; everything else as in 0.4.0", function(c)
  local i = info()
  local p = prepare({ inveq = i, level = IW.LEVEL }, i.byId)
  local base = prepare({ level = IW.LEVEL }, nil)
  c.eq(ids(p.excluded.candidates), SWORDS)
  c.eq(p.excluded.level, {})
  local inP = idSet(p.targets)
  for _, id in ipairs(SWORDS) do c.eq(inP[id], nil, "not offered: " .. id) end
  local rest = {}
  for _, t in ipairs(base.targets) do
    if not idSet({ { id = SWORDS[1] }, { id = SWORDS[2] }, { id = SWORDS[3] } })[t.id] then rest[#rest + 1] = t.id end
  end
  c.eq(ids(p.targets), rest, "the rest is unchanged")
  c.eq(#base.targets, #p.targets + 3, "0.4.0 would have offered them")
  c.eq(p.excludedIds["4002259091"], "aard-inveq: fills empty second")
  c.eq(p.sellCandidates, false)
  c.eq(p.inveq.available, true)
end)

T.test("clean: inveq unavailable (absent, error, timeout) -> exactly 0.4.0's list", function(c)
  local base = prepare({ level = IW.LEVEL }, nil)
  for _, reason in ipairs({ "not installed", "error: boom", "timeout" }) do
    local p = prepare({ level = IW.LEVEL, inveq = { available = false, reason = reason } }, nil)
    c.eq(p.targets, base.targets, reason)
    c.eq(p.excluded.candidates, {}, reason)
    c.eq(p.inveq, { available = false, reason = reason })
  end
  local inBase = idSet(base.targets)
  for _, id in ipairs(SWORDS) do c.eq(inBase[id], true, "0.4.0 offers " .. id) end
end)

T.test("clean: cleanSkipCandidates = false offers the swords again", function(c)
  local i = info()
  local p = prepare({ inveq = i, level = IW.LEVEL, cleanSkipCandidates = false }, i.byId)
  local inP = idSet(p.targets)
  for _, id in ipairs(SWORDS) do c.eq(inP[id], true, "offered: " .. id) end
  c.eq(p.excluded.candidates, {})
  c.eq(p.sellCandidates, true)
  c.eq(p.targets[2].category, "GEAR-CANDIDATE", "grouped after SELL")
  -- and the batch revalidates against a fresh scan
  c.eq((actions.checkPending(p, IW.scan(), IW.ctx({ candidates = i.byId }), 110)), true)
  -- cleanGear = false: no gear at all
  local p2 = prepare({ inveq = i, cleanSkipCandidates = false, cleanGear = false }, i.byId)
  c.eq(idSet(p2.targets)[SWORDS[1]], nil)
end)

T.test("clean: gearLevelMargin 0 changes nothing; 5 leaves out gear 1-5 levels above", function(c)
  local base = prepare({ level = IW.LEVEL }, nil)
  c.eq(prepare({ level = IW.LEVEL, gearLevelMargin = 0 }, nil).targets, base.targets)
  local p = prepare({ level = IW.LEVEL, gearLevelMargin = 5 }, nil)
  local levels = {}
  for _, t in ipairs(p.excluded.level) do levels[#levels + 1] = t.level end
  table.sort(levels)
  c.eq(levels, { 29, 30, 33 }, "29, 30, 33 are within 5 above 28")
  for _, t in ipairs(p.targets) do
    c.truthy(not (t.level > IW.LEVEL and t.level <= IW.LEVEL + 5), "kept out: " .. t.name .. " " .. t.level)
  end
  c.eq(idSet(p.targets)[4001829149], true, "lvl 34 is 6 above: offered")
  c.eq(idSet(p.targets)[4001915201], true, "lvl 28 (= your level): offered")
  -- unknown character level: nothing excluded
  c.eq(prepare({ gearLevelMargin = 5 }, nil).targets, prepare({}, nil).targets)
end)

T.test("safety: an excluded id or a candidate cannot be sold by revalidation", function(c)
  local i = info()
  local s = IW.scan()
  local ctx = IW.ctx({ candidates = i.byId })
  local snap = actions.snapshot(FD.row(s.inventory, SWORDS[1]))
  local ok, why = actions.revalidate("sell", snap, s, ctx)
  c.eq(ok, nil)
  c.truthy(string.find(why, "aard-inveq says it may be an upgrade", 1, true), why)
  -- A tampered pending list: a sword pushed in after the screen was shown.
  local p = prepare({ inveq = i, level = IW.LEVEL }, i.byId)
  p.targets[#p.targets + 1] = actions.snapshot(FD.row(s.inventory, SWORDS[2]), { category = "GEAR" })
  local good, reasons = actions.checkPending(p, s, IW.ctx(), 110)
  c.eq(good, false, "the caller's ctx without the list does not help: the batch's own list and exclusions apply")
  c.truthy(string.find(reasons[1], "excluded from this clean", 1, true), reasons[1])
  -- keep and mark stay allowed (explicit user actions)
  c.truthy(actions.revalidate("keep", snap, s, ctx), "keep")
  c.truthy(actions.revalidate("mark", snap, s, ctx), "mark")
  c.eq(actions.revalidate("dispose", snap, s, ctx), nil, "not marked: no dispose")
end)

---------------------------------------------------------------------------
-- Golden text (colors stripped).

T.test("golden: the plan's inveq section", function(c)
  local i = info()
  local s = IW.scan()
  local ctx = IW.ctx()
  local model = plan.model(s, { rules = ctx.rules, lookup = ctx.lookup, level = IW.LEVEL, inveq = i, now = 0 })
  local lines = plainLines(plan.build(model, { links = true }))
  local at = indexOf(lines, "GEAR - inveq upgrade / empty-slot candidates (3)")
  c.truthy(at, "section present")
  c.eq(slice(lines, at, at + 4), {
    "GEAR - inveq upgrade / empty-slot candidates (3)",
    "  a long sword  lvl 8  score 24  fills empty second [keep] [mark for disposal]",
    "  a long sword x2  lvl 10  score 24  fills empty second [keep] [mark for disposal]",
    "  inveq could not check: above",
    "GEAR (compare with eqcheck first) (15)",
  })
  c.eq(lines[at - 1], "  a bright red ball  lvl 3  list value 3  (sellTypes Trash) [keep] [mark for disposal]",
    "after SELL, before GEAR")
  c.truthy(indexOf(lines, "Totals: SELL 1, GEAR-CANDIDATE 3, GEAR 15, REVIEW 0, REFUSED 0, UNKNOWN 0, "
    .. "MARKED 0, OWNED 0, CONSUMABLE 8, PROTECTED 2, KEPT 2"), "totals")
  -- An upgrade line and the "above your level" note.
  local up = gear.convert({ ok = true, upgrades = { { id = 4001829148, slot = "torso", score = 30, wornScore = 12, diff = 18 } },
    emptySlot = {}, unchecked = {} })
  local m2 = plan.model(s, { rules = ctx.rules, lookup = ctx.lookup, level = IW.LEVEL, inveq = up, now = 0 })
  local l2 = plainLines(plan.build(m2, { links = false }))
  local at2 = indexOf(l2, "GEAR - inveq upgrade / empty-slot candidates (1)")
  c.eq(slice(l2, at2, at2 + 1), {
    "GEAR - inveq upgrade / empty-slot candidates (1)",
    "  a suit jacket  lvl 33  score 30  upgrade for torso (+18)  (above your level)",
  })
  c.eq(indexOf(l2, "  inveq could not check: "), nil, "no unchecked slots: no line")
end)

T.test("golden: without inveq the plan is 0.4.0's (no section, no total)", function(c)
  local s = IW.scan()
  local ctx = IW.ctx()
  for _, i in ipairs({ false, { available = false, reason = "timeout" } }) do
    local model = plan.model(s, { rules = ctx.rules, lookup = ctx.lookup, level = IW.LEVEL, inveq = i or nil, now = 0 })
    local lines = plainLines(plan.build(model, { links = true }))
    for _, l in ipairs(lines) do
      c.eq(string.find(l, "inveq", 1, true), nil, l)
      c.eq(string.find(l, "GEAR-CANDIDATE", 1, true), nil, l)
    end
    c.truthy(indexOf(lines, "GEAR (compare with eqcheck first) (18)"), "the swords are GEAR")
  end
end)

T.test("golden: the clean confirmation screen with the Excluded line", function(c)
  local i = info()
  local p = prepare({ inveq = i, level = IW.LEVEL }, i.byId)
  local lines = plainLines(actions.confirmLines(p))
  local at = indexOf(lines, "Excluded (inveq says these may be upgrades): 3")
  c.truthy(at, "Excluded line")
  c.eq(slice(lines, at - 1, #lines), {
    "Count: 16. Total list value: 411 gold (from invdetails; NOT the shop price, shops pay less).",
    "Excluded (inveq says these may be upgrades): 3",
    "    a long sword  lvl 8  id 4002259091  (fills empty second)",
    "    a long sword  lvl 10  id 4001808540  (fills empty second)",
    "    a long sword  lvl 10  id 4002362004  (fills empty second)",
    "clean only sells: nothing is dropped or sacrificed. Items the shop refuses are listed afterwards.",
    "Items are checked again against a fresh invdata before anything is sent.",
    "[confirm]  [cancel]   or type: invclean confirm / invclean cancel (expires in 60 s)",
  })
  for _, l in ipairs(lines) do c.eq(string.find(l, "long sword  lvl 8  id 4002259091  score", 1, true), nil, "not offered") end
  c.eq(indexOf(lines, actions.GEAR_REMINDER), nil, "inveq checked the gear: no reminder")
end)

T.test("golden: unavailable -> one warning line; the prominent reminder; level exclusions", function(c)
  c.eq(gear.unavailableLine("not installed"),
    "aard-inveq not available (not installed): gear was not checked for upgrades")
  local p = prepare({ inveq = { available = false, reason = "timeout" }, level = IW.LEVEL, gearLevelMargin = 5 }, nil)
  local lines = plainLines(actions.confirmLines(p))
  local at = indexOf(lines, "Excluded (just above your level): 3")
  c.truthy(at, "level line")
  c.eq(slice(lines, at, at + 5), {
    "Excluded (just above your level): 3",
    "    a suit jacket  lvl 33  id 4001829148",
    "    a pair of high-heeled shoes  lvl 29  id 4001829152",
    "    a fashionable briefcase  lvl 30  id 4001915203",
    "!! aard-inveq not available (timeout): the gear in this list was NOT checked for upgrades. !!",
    "!! Gear is included: run eqcheck and keep your upgrades first. !!",
  })
  -- inveq available but candidates offered (cleanSkipCandidates = false): the plain reminder stays.
  local i = info()
  local p2 = prepare({ inveq = i, cleanSkipCandidates = false }, i.byId)
  local l2 = plainLines(actions.confirmLines(p2))
  c.truthy(indexOf(l2, actions.GEAR_REMINDER), "plain reminder")
  c.truthy(indexOf(l2, "  GEAR-CANDIDATE (3)"), "group header")
  c.truthy(indexOf(l2, "    a long sword  lvl 8  id 4002259091  score 24  fills empty second  list value 24"), "sword line")
end)

---------------------------------------------------------------------------
-- Through the package script (tests/fakemudlet.lua).

T.test("glue: plan asks inveq first, sends nothing meanwhile, then shows the section", function(c)
  local api = IW.stubApi("defer")
  local fm = IW.fresh("plan", { api = api })
  fm:input("invclean plan")
  fm:run(20)   -- well inside the 30 s limit
  c.eq(api.calls, 1)
  c.eq(fm.sent, {}, "nothing of invclean's while waiting")
  c.truthy(IW.has(fm, "asking aard-inveq which gear is an upgrade (invclean sends nothing meanwhile)"))
  fm:input("invclean")
  fm:input("invclean plan")
  fm:input("invclean clean")
  c.eq(fm.sent, {}, "other commands wait too")
  c.eq(IW.count(fm, "waiting for aard-inveq (invclean stop aborts)"), 3)
  c.eq(api.calls, 1)
  api.answer()
  fm:run()
  c.eq(fm.sent[1], "invdata", "the scan starts only after the answer")
  c.truthy(IW.has(fm, "GEAR - inveq upgrade / empty-slot candidates (3)\n"
    .. "  a long sword  lvl 8  score 24  fills empty second [keep] [mark for disposal]\n"
    .. "  a long sword x2  lvl 10  score 24  fills empty second [keep] [mark for disposal]\n"
    .. "  inveq could not check: above\n"), IW.out(fm))
  c.eq(IW.has(fm, "not available"), false)
  c.eq(IW.has(fm, "Upgrades ("), false, "no eqcheck output from invclean")
  c.eq(fm.lostEcho, nil)
end)

T.test("glue: clean excludes the swords; confirm sells the rest and the swords stay", function(c)
  local api = IW.stubApi("ok")
  local fm, world = IW.fresh("clean", { api = api })
  fm:input("invclean clean")
  fm:run()
  c.truthy(IW.has(fm, "Excluded (inveq says these may be upgrades): 3\n"
    .. "    a long sword  lvl 8  id 4002259091  (fills empty second)\n"), IW.out(fm))
  c.eq(IW.has(fm, "Gear is included"), false, "no reminder: inveq checked the gear")
  c.eq(IW.mutating(fm), {})
  fm:input("invclean confirm")
  fm:run()
  local sold = IW.mutating(fm)
  c.eq(#sold, 16)
  for _, cmd in ipairs(sold) do
    for _, id in ipairs(SWORDS) do c.truthy(cmd ~= "sell " .. string.format("%.0f", id), cmd) end
  end
  for _, id in ipairs(SWORDS) do c.eq(world.has(id), true, "still carried: " .. id) end
  c.truthy(IW.has(fm, "verified: the inventory matches the result above"))
  c.eq(api.calls, 1, "confirm does not ask inveq again")
end)

T.test("glue: aard-inveq not installed -> one line, 0.4.0 plan, the swords are GEAR", function(c)
  local fm = IW.fresh("absent", {})
  fm:input("invclean plan")
  fm:run()
  c.eq(IW.count(fm, "aard-inveq not available"), 1)
  c.truthy(IW.has(fm, "[invclean] aard-inveq not available (not installed): gear was not checked for upgrades\n"
    .. "[invclean] planning (read-only)"), "the line, then the 0.4.0 start line")
  c.eq(IW.has(fm, "GEAR - inveq"), false)
  c.eq(IW.has(fm, "asking aard-inveq"), false)
  c.truthy(IW.has(fm, "GEAR (compare with eqcheck first) (18)"))
  c.truthy(IW.has(fm, "Totals: SELL 1, GEAR 18, REVIEW 0,"))
  fm:input("invclean clean")
  fm:run()
  c.truthy(IW.has(fm, "    a long sword  lvl 8  id 4002259091  score 24  list value 24\n"), "offered as in 0.4.0")
  c.truthy(IW.has(fm, "!! aard-inveq not available (not installed): the gear in this list was NOT checked for upgrades. !!"))
  c.eq(IW.has(fm, "Excluded"), false)
end)

T.test("glue: inveq errors, fails, has the wrong version or times out -> same as absent", function(c)
  for _, k in ipairs({ { "error", "error: " }, { "fail", "(busy)" }, { "v2", "(api version 2)" } }) do
    local fm = IW.fresh("err-" .. k[1], { api = IW.stubApi(k[1]) })
    fm:input("invclean plan")
    fm:run()
    c.eq(IW.count(fm, "aard-inveq not available"), 1, k[1])
    c.truthy(IW.has(fm, k[2]), k[1])
    c.truthy(IW.has(fm, "GEAR (compare with eqcheck first) (18)"), k[1])
  end
  local fm = IW.fresh("err-timeout", { api = IW.stubApi("never") })
  fm:input("invclean plan")
  fm:run(29)
  c.eq(fm.sent, {}, "nothing for 29 s")
  fm:run()
  c.truthy(IW.has(fm, "aard-inveq not available (timeout): gear was not checked for upgrades"))
  c.eq(fm.sent[1], "invdata", "then the 0.4.0 scan")
  c.truthy(IW.has(fm, "GEAR (compare with eqcheck first) (18)"))
  local fm2 = IW.fresh("err-timeout2", { api = IW.stubApi("never") })
  fm2.env.aard.config.inveqTimeoutSec = 3
  fm2:input("invclean plan")
  fm2:run(3.5)
  c.truthy(IW.has(fm2, "(timeout)"), "inveqTimeoutSec")
end)

T.test("glue: inveq busy (eqcheck running) -> nothing sent, inveq not asked", function(c)
  local api = IW.stubApi("ok")
  api.busy = true
  local fm = IW.fresh("busy", { api = api })
  for _, cmd in ipairs({ "invclean plan", "invclean clean", "invclean", "invclean deep", "invclean dispose" }) do
    fm:input(cmd)
    fm:run()
  end
  c.eq(fm.sent, {})
  c.eq(api.calls, 0)
  c.eq(IW.count(fm, "aard-inveq is scanning (eqcheck, a lookup or a recording); try again when it is done"), 5)
end)

T.test("glue: invclean stop while waiting; the late answer starts nothing", function(c)
  local api = IW.stubApi("defer")
  local fm = IW.fresh("stop", { api = api })
  fm:input("invclean plan")
  fm:input("invclean stop")
  c.truthy(IW.has(fm, "stopped waiting for aard-inveq"))
  api.answer()
  fm:run()
  c.eq(fm.sent, {})
  fm:input("invclean plan")
  c.eq(api.calls, 2, "a new plan asks again")
end)

T.test("glue: cleanSkipCandidates = false and gearLevelMargin from the settings", function(c)
  local fm = IW.fresh("settings", { api = IW.stubApi("ok") })
  fm.env.aard.config.cleanSkipCandidates = false
  fm:input("invclean clean")
  fm:run()
  c.truthy(IW.has(fm, "  GEAR-CANDIDATE (3)\n"), "offered again")
  c.truthy(IW.has(fm, "Gear is included: run eqcheck and keep your upgrades first."))
  fm:input("invclean cancel")
  fm.env.aard.config.cleanSkipCandidates = true
  fm.env.aard.config.gearLevelMargin = 5
  fm:input("invclean clean")
  fm:run()
  c.truthy(IW.has(fm, "Excluded (just above your level): 3\n"))
end)

T.test("glue: uninstall while waiting leaves nothing behind", function(c)
  local api = IW.stubApi("never")
  -- Session C setup: invmon left off (silent), since aard-scripts turns the
  -- tags off again on uninstall when it turned them on (sends `invmon`)
  local fm = IW.fresh("uninstall", { api = api, invmon = "silent" })
  fm:input("invclean plan")
  fm:uninstall("aard-scripts")   -- Session C: one package
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "aard"), nil)
  fm:run()
  c.eq(fm.sent, {})
end)

-- Tag isolation: aard-inveq's own output must not be taken or hidden by
-- invclean when invclean did not ask for it.
local INVEQ_LINES = {
  IW.PROMPT .. "{eqdata}",
  "3941932836,,a plain robe,10,7,0,5,-1",
  "{/eqdata}",
  IW.PROMPT,
  "Comparing worn 'a plain robe' to worn/inventory items:",
  "",
  "Wear Location   Lvl Item Description               Object Id    Score",
  "--------------- --- ------------------------------ ---------- -------",
  "** This Item **  10 a plain robe                   3941932836      10",
  "[ 1 items listed ]",
  IW.PROMPT .. "{invdata}",
  "4002259091,,a long sword,8,5,0,-1,-1",
  "{/invdata}",
  IW.PROMPT,
}

T.test("isolation: invclean ignores inveq's tags and replies (idle and while waiting)", function(c)
  local api = IW.stubApi("defer")
  local fm = IW.fresh("isolation", { api = api })
  local first = #fm.screen + 1   -- Session C setup: after the invmon handshake
  for _, l in ipairs(INVEQ_LINES) do fm:line(l) end
  fm:input("invclean plan")   -- now waiting: inveq "scans"
  for _, l in ipairs(INVEQ_LINES) do fm:line(l) end
  for i = first, #fm.screen do
    local s = fm.screen[i]
    c.eq(s.deleted, false, "kept: " .. s.line .. " (" .. i .. ")")
    c.eq(s.shown, s.line, "not edited: " .. s.line)
  end
  c.eq(fm.env.aard.ic.scanner:wantsLines(), false)
  c.eq(fm.sent, {})
  api.answer()
  fm:run()
  c.truthy(IW.has(fm, "GEAR - inveq upgrade / empty-slot candidates (3)"), "the plan still works")
end)

-- aard-inveq 0.5.1: while a shield is worn it skips the `second` slot
-- (dual wield would remove the shield). The swords are then no longer in
-- emptySlot, and invclean must treat them as ordinary gear.
local function skippedResult()
  local r = IW.apiResult()
  r.emptySlot = {}
  r.skipped = { { slot = "second", reason = "shield" } }
  return r
end

T.test("inveq skipped the slot: the swords are ordinary GEAR and clean offers them", function(c)
  local i = gear.convert(skippedResult())
  c.eq(i.available, true)
  c.eq(i.count, 0)
  local s = IW.scan()
  local ctx = IW.ctx({ candidates = i.byId })
  for _, id in ipairs(SWORDS) do
    local row = FD.row(s.inventory, id)
    c.eq(actions.verdict(row, ctx.lookup(row), ctx).category, "GEAR", tostring(id))
  end
  local fm, world = IW.fresh("skipped", { api = IW.stubApi("ok", skippedResult()) })
  fm:input("invclean plan")
  fm:run()
  c.truthy(IW.has(fm, "GEAR - inveq upgrade / empty-slot candidates (0)\n  inveq could not check: above\n"
    .. "GEAR (compare with eqcheck first) (18)\n"), IW.out(fm))
  c.truthy(IW.has(fm, "  a long sword  wield  lvl 8  score 24 [keep] [mark for disposal]\n"))
  fm:input("invclean clean")
  fm:run()
  c.truthy(IW.has(fm, "    a long sword  lvl 8  id 4002259091  score 24  list value 24\n"), "offered")
  c.eq(IW.has(fm, "Excluded (inveq says"), false)
  fm:input("invclean confirm")
  fm:run()
  local sold = {}
  for _, cmd in ipairs(IW.mutating(fm)) do sold[cmd] = true end
  for _, id in ipairs(SWORDS) do
    c.eq(sold["sell " .. string.format("%.0f", id)], true, "sold " .. id)
    c.eq(world.has(id), false)
  end
end)
