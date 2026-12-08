-- Session B: the [wear] link, the package's one mutating command. A click
-- re-reads the inventory (verify: one invdata), then checks that the id is
-- still carried, still a candidate in the CURRENT analysis (same
-- gearGeneration) and that the level is unchanged; otherwise one refusal
-- line and nothing sent. Tags here are synthetic (format of fixtures/invmon_0*).
local T = require("testlib")
local EG = require("eqglue")
local EW = require("eqworld")
local sender = require("aard.sender")
local report = require("aard.eq_report")

local BADGE = 4000199195
local SHIELD = 3885544001

local function withLinks(name, opts)
  opts = opts or {}
  opts.config = "return { links = true }\n"
  local fm = EG.fresh("wear-" .. name, opts)
  fm:input("eqcheck")
  fm:run()
  fm.sent, fm.echoed = {}, {}
  return fm
end

local function wears(fm)
  local n = 0
  for _, cmd in ipairs(fm.sent) do if string.find(cmd, "^wear ") then n = n + 1 end end
  return n
end

local function invdataWithout(id)
  local out = {}
  for line in string.gmatch(EW.fixture("invdata.txt"), "[^\n]+") do
    if not string.find(line, "^" .. id .. ",") then out[#out + 1] = line end
  end
  return table.concat(out, "\n") .. "\n" .. EG.PROMPT
end

T.test("a click: verify, checks, then exactly the link's command", function(c)
  local fm = withLinks("ok")
  c.eq(#fm.links, 1)
  c.eq(fm.links[1].command, "if aard and aard.eqWear then aard.eqWear(1) end")
  fm:click(1)
  fm:run()
  c.eq(fm.sent, { "invdata", "wear 4000199195" })
  c.eq(EG.echoed(fm), "", "nothing printed")
end)

T.test("refused: the item left the inventory (verify sees it gone)", function(c)
  local fm = withLinks("gone")
  fm.responses.invdata = invdataWithout(BADGE)
  fm:click(1)
  fm:run()
  c.eq(fm.sent, { "invdata" })
  c.eq(wears(fm), 0)
  c.truthy(EG.has(fm, "[inveq] [wear] not sent: you no longer carry 4000199195; run eqcheck again"), "one line")
end)

T.test("refused: the analysis changed (gear changed after the report)", function(c)
  local fm = withLinks("gear")
  fm:line("{invmon}1," .. SHIELD .. ",-1,23")
  fm:click(1)
  fm:run()
  c.eq(wears(fm), 0)
  c.truthy(EG.has(fm, "[wear] not sent: your gear changed since that eqcheck; run eqcheck again"), "one line")
  -- A new eqcheck makes a new link that works.
  fm.sent = {}
  fm:input("eqcheck")
  fm:run()
  local n = #fm.links
  fm.sent = {}
  fm:click(n)
  fm:run()
  c.eq(fm.sent, { "invdata", "wear 4000199195" })
end)

T.test("refused: the level changed", function(c)
  local fm = withLinks("level", { gmcp = { char = { status = { level = 28 } } } })
  fm:gmcpStatus(29)
  fm:run()
  fm:click(1)
  fm:run()
  c.eq(wears(fm), 0)
  c.truthy(EG.has(fm, "[wear] not sent: your level changed since that eqcheck; run eqcheck again"), "one line")
end)

T.test("refused: no longer a candidate (minDiff raised, eqcheck again, old link clicked)", function(c)
  local fm = withLinks("candidate")
  local q = fm.env.aard.eq
  local old = q.links[1]
  fm.env.aard.config.minDiff = 30
  fm:input("eqcheck")
  fm:run()
  c.eq(#fm.links, 1, "the new report has no link")
  q.links[1] = old -- the old report's link, still on screen
  fm.sent = {}
  fm:click(1)
  fm:run()
  c.eq(wears(fm), 0)
  c.truthy(EG.has(fm, "4000199195 is no longer a candidate"), "one line")
end)

T.test("refused: a link number that does not exist; busy", function(c)
  local fm = withLinks("stale")
  fm.env.aard.eqWear(7)
  fm:run()
  c.eq(fm.sent, {})
  c.truthy(EG.has(fm, "[wear] not sent: this link is out of date"), "stale")
  fm:input("eqcheck fresh")
  fm.env.aard.eqWear(1)
  fm:run()
  c.eq(wears(fm), 0)
  c.truthy(EG.has(fm, "[wear] not sent: busy"), "busy")
end)

T.test("the link's command forms: exactly aard-inveq's, digits-only ids", function(c)
  c.eq(report.wearCommand({ item = { id = BADGE }, slot = "body", paired = false }), "wear 4000199195")
  c.eq(report.wearCommand({ item = { id = 3999832649 }, slot = "neck2", paired = true }), "wear 3999832649 neck2")
  c.eq(report.wearCommand({ item = { id = -1 }, slot = "body" }), nil)
  c.eq(sender.isWear("wear 4000199195"), true)
  c.eq(sender.isWear("wear 3999832649 neck2"), true)
  c.eq(sender.isWear("wear all"), false)
end)

T.test("links off: no link, nothing clickable", function(c)
  local fm = EG.fresh("wear-off")
  fm:input("eqcheck")
  fm:run()
  c.eq(#fm.links, 0)
  c.eq(next(fm.env.aard.eq.links), nil)
end)
