-- Session B: eqcheck on the model. The cheap refresh, the analysis cache
-- (gearGeneration, level, settings, eqAnalysisMaxAgeSec), eqcheck fresh.
-- The game is aard-inveq's recorded character (tests/eqworld.lua); invmon
-- tags in these tests are synthetic, in the format of fixtures/invmon_0*.
local T = require("testlib")
local EG = require("eqglue")
local EW = require("eqworld")

local SHIELD = 3885544001   -- worn at wear-loc 23 (eqdata.txt)
local BADGE = 4000199195    -- the body upgrade

local function count(list, pattern)
  local n = 0
  for _, cmd in ipairs(list) do if string.find(cmd, pattern) then n = n + 1 end end
  return n
end

-- A model seeded by a first eqcheck, invmon on (events mode).
local function primed(name, opts)
  local fm = EG.fresh("cache-" .. name, opts)
  fm:input("eqcheck")
  fm:run()
  fm.sent, fm.echoed = {}, {}
  return fm
end

local function eqcheck(fm, args)
  fm:input("eqcheck" .. (args and (" " .. args) or ""))
  fm:run()
  return fm.sent
end

local REPORT_HEAD = "eqcheck\nUpgrades (1)\n  body     Neophyte's Glyph-woven Shirt (10) -> a constable badge (lvl 17) (35)  +25  4000199195\n"

T.test("events on: the first eqcheck seeds the model, the second sends nothing and says so", function(c)
  local fm = EG.fresh("cache-first")
  c.eq(fm.invmon.state, "on", "invmon on at the first prompt")
  eqcheck(fm)
  c.eq(fm.sent[1], "invdata", "seed: invdata")
  c.eq(count(fm.sent, "^compare "), 24)
  c.eq(count(fm.sent, "^wearable$"), 1)
  local first = EG.echoed(fm)
  c.truthy(string.find(first, REPORT_HEAD, 1, true), "report")
  fm.sent, fm.echoed = {}, {}
  fm:run(fm.now + 42)
  eqcheck(fm)
  c.eq(fm.sent, {}, "zero commands")
  local out = EG.echoed(fm)
  c.truthy(string.find(out, "(using data from 42s ago; eqcheck fresh to rescan)\n" .. REPORT_HEAD, 1, true), "dim line, same report")
  c.truthy(not string.find(out, "scanning", 1, true), "no 'scanning' line")
  c.eq(fm.colors[#fm.colors - 0] ~= nil, true)
  local dim = false
  for _, col in ipairs(fm.colors) do if col == "dim_grey" then dim = true end end
  c.truthy(dim, "the line is dim")
  c.eq(fm.env.aard.eq.stats.cacheHits, 1)
end)

T.test("a cached report is the same text as the scanned one", function(c)
  local fm = EG.fresh("cache-same")
  eqcheck(fm)
  local a = fm.env.aard.eq.lastReport
  local plain = require("aard.eq_report").plain
  local before = plain(a)
  fm.echoed = {}
  eqcheck(fm)
  c.eq(plain(fm.env.aard.eq.lastReport), before)
end)

T.test("wear / remove (invmon events) change gearGeneration: the next eqcheck rescans", function(c)
  local fm = primed("wear")
  local gen = fm.env.aard.api.gearGeneration()
  fm:line("You stop using an Aylorian Shield.")
  fm:line("{invmon}1," .. SHIELD .. ",-1,23")
  c.truthy(fm.env.aard.api.gearGeneration() > gen, "gear generation moved")
  eqcheck(fm)
  c.eq(count(fm.sent, "^compare "), 23, "every compare again (the shield slot is empty now)")
  c.eq(count(fm.sent, "^invdata$") + count(fm.sent, "^eqdata$") + count(fm.sent, "^wearable$"), 0,
    "events on: no refresh, wearable cached")
  c.truthy(EG.has(fm, "  second: skipped (an item is held; dual wield would remove it)"),
    "the shield no longer blocks second; the held potion still does")
  fm.sent = {}
  fm:line("{invmon}2," .. SHIELD .. ",-1,23")
  eqcheck(fm)
  c.eq(count(fm.sent, "^compare "), 24, "wear: rescan")
  fm.sent = {}
  eqcheck(fm)
  c.eq(fm.sent, {}, "unchanged: cached again")
end)

T.test("a new wearable item (loot) rescans; a potion does not", function(c)
  local fm = primed("loot")
  fm:line("{invitem}4100000001,,a dusty potion,1,8,0,-1,-1")
  fm:line("{invmon}4,4100000001,-1,-1")
  eqcheck(fm)
  c.eq(fm.sent, {}, "potion: not gear, cache served")
  fm:line("{invitem}4100000002,,a shiny helm,5,7,0,-1,-1")
  fm:line("{invmon}4,4100000002,-1,-1")
  eqcheck(fm)
  c.eq(count(fm.sent, "^compare "), 24, "armor: rescan")
end)

T.test("a level change rescans", function(c)
  local fm = primed("level")
  fm:gmcpStatus(30)
  fm:run()
  eqcheck(fm)
  c.eq(count(fm.sent, "^compare "), 24)
end)

T.test("the analysis expires after eqAnalysisMaxAgeSec", function(c)
  local fm = primed("ttl")
  fm:run(fm.now + 599)
  eqcheck(fm)
  c.eq(fm.sent, {}, "599 s: cached")
  fm:run(fm.now + 2)
  eqcheck(fm)
  c.eq(count(fm.sent, "^compare "), 24, "after 600 s: rescan (compares too)")
  c.eq(count(fm.sent, "^wearable$"), 0, "the wearable table is kept for the session")
end)

T.test("eqcheck fresh ignores every cache, the wearable table too", function(c)
  local fm = primed("fresh")
  eqcheck(fm, "fresh")
  c.eq(fm.sent[1], "wearable")
  c.eq(count(fm.sent, "^compare "), 24)
  c.truthy(EG.has(fm, "eqcheck: scanning"), "announced")
  c.truthy(not EG.has(fm, "using data from"), "not served from the cache")
end)

T.test("a settings change invalidates the analysis, the compares and the wearable table", function(c)
  local fm = primed("config")
  fm.env.aard.config.minDiff = 30
  eqcheck(fm)
  c.eq(fm.sent[1], "wearable")
  c.eq(count(fm.sent, "^compare "), 24)
  c.truthy(EG.has(fm, "No upgrades: nothing you carry beats what you wear"), "minDiff 30 applied")
  fm.sent = {}
  eqcheck(fm)
  c.eq(fm.sent, {}, "the new key is cached in turn")
end)

T.test("an uncertain model or dirty carried/worn items: the cheap refresh first", function(c)
  local fm = primed("uncertain")
  fm.env.aard.engine.model:setUncertain("test")
  eqcheck(fm)
  c.eq(fm.sent, { "invdata", "eqdata" }, "refresh, then the unchanged gear is served from the cache")
  c.truthy(EG.has(fm, "using data from"), "cached after the refresh")
  fm.sent = {}
  -- An event for an unknown worn id: a dirty stub (and a refresh request).
  fm.env.aard.config.autoRefresh = false
  fm.env.aard.engine.model.uncertain = false
  fm:line("{invmon}2,4100000009,-1,27")
  c.eq(fm.env.aard.api.counts().dirty, 1)
  eqcheck(fm)
  c.eq({ fm.sent[1], fm.sent[2] }, { "invdata", "eqdata" }, "dirty: refresh first")
  c.eq(fm.env.aard.api.counts().dirty, 0, "the refresh cleaned the stub")
end)

T.test("no-events mode: every eqcheck starts with exactly invdata + eqdata", function(c)
  local fm = EG.fresh("cache-noevents", { invmon = "silent" })
  fm:run(fm.now + 10)
  c.eq(fm.env.aard.engine.toggle.state, "noevents")
  eqcheck(fm)
  fm.sent = {}
  fm:run(fm.now + 11)
  eqcheck(fm)
  c.eq(fm.sent, { "invdata", "eqdata" }, "the cheap refresh and nothing else")
  c.truthy(EG.has(fm, "using data from"), "unchanged gear: cached analysis")
  fm.sent = {}
  fm:run(fm.now + 5)
  eqcheck(fm)
  c.eq(fm.sent, {}, "within eqFreshSec (10 s) of the last read: nothing")
end)

T.test("no-events mode: a change the game shows only in invdata/eqdata rescans", function(c)
  local fm = EG.fresh("cache-noevents2", { invmon = "silent" })
  fm:run(fm.now + 10)
  eqcheck(fm)
  fm.sent = {}
  -- The shield was removed without tags: eqdata no longer lists it.
  local eqText = EW.eqdataText{ drop = { "shield" } }
  fm.responses.eqdata = eqText .. "\n" .. EG.PROMPT
  fm:run(fm.now + 11)
  eqcheck(fm)
  c.eq({ fm.sent[1], fm.sent[2] }, { "invdata", "eqdata" })
  c.eq(count(fm.sent, "^compare "), 23, "gear changed: rescan")
end)

T.test("events on and a trusted model: neither invdata nor eqdata", function(c)
  local fm = primed("trusted")
  fm:run(fm.now + 300)
  fm.env.aard.config.eqAnalysisMaxAgeSec = 100
  eqcheck(fm)
  c.eq(count(fm.sent, "^invdata") + count(fm.sent, "^eqdata"), 0)
  c.eq(count(fm.sent, "^compare "), 24, "expired: compares only")
end)

-- Synthetic invdetails replies for every carried item of a deep type (no
-- wear location: nothing found, but each lookup succeeds and is cached).
local function invdetailsReplies()
  local r = {}
  local inv = require("aard.eq_itemdata").parseInvdata(EW.fixture("invdata.txt"))
  local types = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true }
  for _, it in ipairs(inv.items) do
    if types[it.type] then
      local id = string.format("%.0f", it.id)
      r["invdetails " .. id] = "{invdetails}\n{invheader}" .. id .. "|1|Armor|1|1||||||||||0\n{/invdetails}\n" .. EG.PROMPT
    end
  end
  return r
end

T.test("eqcheck deep reuses the cached analysis and the invdetails cache", function(c)
  local fm = primed("deep", { responses = invdetailsReplies() })
  eqcheck(fm, "deep")
  local looked = count(fm.sent, "^invdetails ")
  c.truthy(looked > 10, "lookups")
  c.eq(count(fm.sent, "^compare "), 0, "analysis from the cache")
  fm.sent = {}
  eqcheck(fm, "deep")
  c.eq(count(fm.sent, "^invdetails "), 0, "details cached by object id")
end)

T.test("onChange: the cache is dropped at the gear change itself, not by TTL", function(c)
  local fm = primed("onchange")
  local q = fm.env.aard.eq
  c.truthy(q.analysisCache ~= nil, "cached")
  fm:line("{invmon}1," .. SHIELD .. ",-1,23")
  c.eq(q.analysisCache, nil, "dropped by the model's onChange")
  c.eq(next(q.compareCache), nil, "compares dropped too")
end)

T.test("screen: no raw tags or bare prompts left during eqcheck's reads (tags on the prompt's line)", function(c)
  -- Every reply's opening tag shares the previous prompt's line, as Mudlet
  -- shows it (fixtures/mudlet_01): "[...] > {invdata}".
  local P = EG.PROMPT
  local r = invdetailsReplies()
  for k, v in pairs(r) do r[k] = P .. v end
  r.invdata = P .. EW.fixture("invdata.txt") .. "\n" .. P
  r.eqdata = P .. EW.eqdataText() .. "\n" .. P
  local fm = EG.fresh("cache-screen", { invmon = "silent", responses = r })
  fm:run(fm.now + 10)
  eqcheck(fm)
  fm:run(fm.now + 11)
  fm.screen = {}
  eqcheck(fm, "deep")
  local shown = {}
  for _, s in ipairs(fm.screen) do
    if not s.deleted and s.shown ~= "" then shown[#shown + 1] = s.shown end
  end
  for _, l in ipairs(shown) do
    c.truthy(not string.find(l, "{", 1, true), "no tag left: " .. l)
  end
  c.eq(#shown, 1, "one prompt left: the last one")
  c.eq(shown[1], P)
  c.truthy(EG.has(fm, "eqcheck deep: ok"), "the deep report")
end)

T.test("screen: wearable's header on the prompt's line is hidden (seen in Mudlet, 0.2.0)", function(c)
  -- fixtures: the Mudlet console showed
  -- "[1003/1003hp ...] > Num Keyword       Description                     Wear Flag"
  -- left over after the first eqcheck of a session (the wearable reply came
  -- right after the seeding reads, on their last prompt's line).
  local P = EG.PROMPT
  local fm = EG.fresh("cache-header", { invmon = "silent", responses = {
    wearable = P .. EW.fixture("wearable.txt") .. "\n" .. P,
    ["compare body wearable"] = P .. EW.fixture("compare_body_wearable.txt") .. "\n" .. P,
  } })
  fm:run(fm.now + 10)
  fm.screen = {}
  eqcheck(fm)
  local shown = {}
  for _, s in ipairs(fm.screen) do
    if not s.deleted and s.shown ~= "" then shown[#shown + 1] = s.shown end
  end
  c.eq(shown, { P }, "only the last prompt is left")
  c.truthy(EG.has(fm, REPORT_HEAD), "the report")
end)

T.test("eqcheck deep from the invdetails cache: 'looking up' comes before the report (seen in Mudlet, 0.2.1)", function(c)
  local fm = primed("deeporder", { responses = invdetailsReplies() })
  eqcheck(fm, "deep")
  fm.echoed, fm.sent = {}, {}
  eqcheck(fm, "deep")
  c.eq(count(fm.sent, "^invdetails "), 0, "all from the cache")
  local out = EG.echoed(fm)
  local a = string.find(out, "eqcheck deep: looking up", 1, true)
  local b = string.find(out, "\neqcheck\n", 1, true)
  c.truthy(a and b and a < b, "order: " .. out)
end)
