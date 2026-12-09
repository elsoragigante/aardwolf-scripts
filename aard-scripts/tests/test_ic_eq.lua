-- Session C: invclean's GEAR-CANDIDATE from the built-in eqcheck, in
-- process (aard.eq's API object, not the `inveq` global), on aard-inveq's
-- recorded character (tests/eqworld.lua); the model-driven plan (zero
-- commands when the model is trusted, the cheap refresh when it is not);
-- and the screen after `invclean plan` with Mudlet's prompt lines. The
-- invdetails replies for the deep scan are synthetic headers in the format
-- of aard-invclean's fixture 05.
local T = require("testlib")
local EG = require("eqglue")
local EW = require("eqworld")
local itemdata = require("aard.itemdata")

local P = EG.PROMPT

-- A synthetic {invdetails} reply for every carried row.
local function invdetailsReplies()
  local r = {}
  for line in string.gmatch(EW.fixture("invdata.txt"), "[^\n]+") do
    local it = itemdata.parseLine(line)
    if it then
      local id = string.format("%.0f", it.id)
      local wear = (it.type == 5 and "wield") or (it.type == 7 and "body") or ""
      local header = string.format("%s|%d|%s|%d|10|%s|magic, v3|||||||%d", id, it.level,
        itemdata.typeName(it.type), it.level * 2, wear, it.level)
      r["invdetails " .. id] = P .. "{invdetails}\n{invheader}" .. header .. "\n{/invdetails}\n" .. P
    end
  end
  return r
end

local function fresh(name, opts)
  opts = opts or {}
  local r = invdetailsReplies()
  for k, v in pairs(opts.responses or {}) do r[k] = v end
  opts.responses = r
  local fm = EG.fresh("ic-" .. name, opts)
  fm.env.aard.config.deepMax = 200
  return fm
end

local function plan(fm, all)
  fm:input(all and "invclean plan all" or "invclean plan")
  fm:run()
end

local function count(list, pattern)
  local n = 0
  for _, s in ipairs(list) do if string.find(s, pattern) then n = n + 1 end end
  return n
end

T.test("the built-in eqcheck answers invclean in process: the upgrade and the swords are GEAR-CANDIDATE", function(c)
  local fm = fresh("eq", { offhandFree = true })
  plan(fm)
  local out = EG.echoed(fm)
  c.truthy(string.find(out, "[invclean] asking aard-inveq which gear is an upgrade (invclean sends nothing meanwhile)", 1, true), out)
  c.truthy(string.find(out, "GEAR - inveq upgrade / empty-slot candidates (", 1, true), out)
  c.truthy(string.find(out, "upgrade for body (+25)", 1, true), out)
  c.truthy(string.find(out, "fills empty second", 1, true), out)
  c.eq(string.find(out, "not available", 1, true), nil)
  c.eq(rawget(fm.env, "inveq"), nil, "no global: in process")
  local info = fm.env.aard.ic.gearInfo
  c.eq(info.byId["4000199195"].kind, "upgrade")
  for _, id in ipairs({ "4000257236", "3997755035", "3998886115" }) do
    c.eq(info.byId[id] and info.byId[id].kind, "empty", id)
  end
  c.truthy(count(fm.sent, "^compare ") > 0, "the sweep ran")
  c.eq(count(fm.sent, "^sell ") + count(fm.sent, "^keep ") + count(fm.sent, "^drop "), 0)
end)

T.test("a second plan with invmon on sends nothing (model, analysis and details cached)", function(c)
  local fm = fresh("zero")
  plan(fm)
  c.truthy(#fm.sent > 0)
  fm.sent = {}
  fm:run(fm.now + 30)
  plan(fm)
  c.eq(fm.sent, {}, "zero commands")
  c.truthy(EG.has(fm, "GEAR - inveq upgrade / empty-slot candidates"), "the section again")
  -- eqcheck shares the same analysis cache: nothing sent either
  fm:input("eqcheck")
  fm:run()
  c.eq(fm.sent, {})
  c.truthy(EG.has(fm, "(using data from"), "the dim cached line")
end)

T.test("without invmon events: the cheap refresh first, only what is not fresh", function(c)
  local fm = fresh("refresh", { invmon = "silent", config = "return { eqFreshSec = 60 }\n" })
  fm:run(fm.now + 10)
  plan(fm)
  fm.sent = {}
  plan(fm)
  c.eq(fm.sent, {}, "within eqFreshSec of the reads: nothing")
  fm:run(fm.now + 61)
  fm.sent = {}
  plan(fm)
  -- eqcheck's refresh (invdata + eqdata; its analysis is cached: no compare),
  -- then invclean's own: the keyring and the bag (invdata is fresh now)
  c.eq(fm.sent, { "invdata", "eqdata", "keyring data", "invdata 3887193971" })
end)

T.test("a model that is uncertain gets the full scan first", function(c)
  local fm = fresh("uncertain")
  plan(fm)
  fm.env.aard.engine.model:setUncertain("test")
  fm.sent = {}
  plan(fm)
  c.eq(count(fm.sent, "^invdata$"), 2, "eqcheck's refresh, then the full scan")
  c.eq(count(fm.sent, "^keyring data$"), 1)
  c.eq(fm.env.aard.engine.model.uncertain, false)
end)

T.test("the eqcheck answer times out (no wearable reply): one line, the plan without it", function(c)
  local fm = fresh("timeout", { responses = { wearable = false } })
  plan(fm)
  c.truthy(EG.has(fm, "[invclean] aard-inveq not available (timeout): gear was not checked for upgrades"), EG.echoed(fm))
  c.truthy(EG.has(fm, "invclean plan (read-only)"))
  c.eq(string.find(EG.echoed(fm), "GEAR - inveq", 1, true), nil)
end)

T.test("screen: `invclean plan` leaves no raw tag and no bare prompt but the last (tags on the prompt's line)", function(c)
  -- Every reply's opening line shares the previous prompt's line, as Mudlet
  -- shows it (fixtures/mudlet_01). aard-invclean 0.5.0 left four bare
  -- prompts here (its reads cut the tag and kept the prompt).
  local r = invdetailsReplies()
  for k, v in pairs(EW.responses()) do r[k] = v end
  for k, v in pairs(r) do
    if string.sub(v, 1, #P) ~= P then r[k] = P .. v end
  end
  local fm = EG.fresh("ic-screen", { invmon = "silent", responses = r })
  fm.env.aard.config.deepMax = 200
  fm:run(fm.now + 10)
  fm.screen = {}
  plan(fm)
  local shown = {}
  for _, s in ipairs(fm.screen) do
    if not s.deleted and s.shown ~= "" then shown[#shown + 1] = s.shown end
  end
  for _, l in ipairs(shown) do
    c.truthy(not string.find(l, "{", 1, true), "no tag left: " .. l)
  end
  c.eq(shown, { P }, "one prompt left: the last one")
  c.truthy(EG.has(fm, "invclean plan (read-only)"), "the plan")
  c.truthy(count(fm.sent, "^invdetails ") > 0 and count(fm.sent, "^compare ") > 0, "every kind of read ran")
end)

T.test("the [wear] link's re-read leaves no bare prompt before the wear reply", function(c)
  local fm = EG.fresh("ic-wear", { config = "return { links = true }\n" })
  fm:input("eqcheck")
  fm:run()
  local wear = 0
  for i, l in ipairs(fm.links) do if l.text == "[wear]" then wear = i end end
  c.truthy(wear > 0, "a link")
  fm.responses["wear 4000199195"] = "You wear a ragged black suit on your body.\n\n" .. P
  fm.screen = {}
  fm:click(wear)
  fm:run()
  c.eq(fm.sent[#fm.sent], "wear 4000199195")
  local shown = {}
  for _, s in ipairs(fm.screen) do
    if not s.deleted and s.shown ~= "" then shown[#shown + 1] = s.shown end
  end
  c.eq(shown, { "You wear a ragged black suit on your body.", P }, "the read's own prompt is gone")
end)
