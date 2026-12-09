-- Session C: reply handling with invmon on. {invmon}/{invitem} lines are the
-- model's and never an anomaly; success comes from the reply TEXT, matched
-- by ITEM NAME, so a kill, loot or the corpse's autosacrifice arriving in
-- the middle of an action is skipped, never taken for its reply; the
-- invmon events then confirm the result (a missing or wrong one goes to
-- drift.log, never stops). The kill/loot/autosacrifice lines are the real
-- ones of fixtures/invmon_02_loot_pickup.txt; their interleaving with the
-- action replies, and every tag position, is synthetic.
local T = require("testlib")
local G = require("ic_game")
local execute = require("aard.ic_execute")
local messages = require("aard.ic_messages")
local util = require("aard.util")

local P = G.PROMPT
local KILL = util.toLines(T.fixture("invmon_02_loot_pickup.txt"))   -- 13 real lines
local CORPSE_SAC = KILL[13]

local function confirm(fm)
  fm:input("invclean confirm")
  fm:run()
end

T.test("fixture invmon_02: the kill, loot and autosacrifice lines are recognised as unrelated", function(c)
  local ball = { name = "a bright red ball" }
  local expect = { "kill", "experience", "experience", "experience", "experience", "loot", nil, nil, nil, nil,
    "loot", "loot", "autosacrifice (the earth covered corpse of a lizardman hunter)" }
  for i, l in ipairs(KILL) do
    if not string.find(l, "^{inv") then c.eq(messages.unrelated(l, ball), expect[i], l) end
  end
  -- the item's own sacrifice line is NOT unrelated: it is the reply
  c.eq(messages.unrelated("The Foundation gives you 3 gold coins for a bright red ball.", ball), nil)
  c.eq(messages.unrelated("The Foundation is not impressed with a bright red ball.", ball), nil)
  c.eq(messages.unrelated("You sell a bright red ball to Xena for 1 gold.", ball), nil)
  c.eq(messages.unrelated(P .. "You can't do that here.", ball), nil, "anything else stays an anomaly")
end)

T.test("executor: tags cut out of every line; a tag on the prompt's line is a bare prompt", function(c)
  c.eq(execute.stripTags("{invmon}3,4100000011,-1,-1"), "")
  c.eq(execute.stripTags(P .. "{invmon}3,4100000011,-1,-1"), P)
  c.eq(execute.stripTags("{invitem}4100000011,K,a bright red ball,3,10,0,-1,-1"), "")
  c.eq(execute.stripTags("You sell x.{invmon}3,1,-1,-1"), "You sell x.")
end)

T.test("sell with the tags before, after and on the prompt's line: sold, no anomaly, confirmed", function(c)
  local fm, world, h = G.fresh("tags", { tags = false })
  G.prepare(fm, "clean")
  local function sell(idstr, where)
    return function(cmd)
      local text = world.default(cmd)
      local tag = "{invmon}3," .. idstr .. ",-1,-1"
      if where == "before" then return tag .. "\n" .. text end
      if where == "after" then return (string.gsub(text, "\n\n", "\n" .. tag .. "\n", 1)) end
      return (string.gsub(text, "^", P .. tag .. "\n", 1))
    end
  end
  world.reply["sell 4100000011"] = sell("4100000011", "before")
  world.reply["sell 4100000012"] = sell("4100000012", "after")
  world.reply["sell 4100000013"] = sell("4100000013", "prompt")
  world.reply["sell 4100000029"] = sell("4100000029", "before")
  confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013", "sell 4100000029" })
  c.truthy(G.has(fm, "Sold 4 items for 29 gold"), G.out(fm))
  c.eq(string.find(G.out(fm), "Stopped", 1, true), nil)
  c.eq(fm.env.aard.engine.drifts, 0, "every sale confirmed by its {invmon}3")
  c.eq(G.readFile(h .. "/aard-scripts-data/drift.log"), nil)
end)

T.test("a kill with loot and autosacrifice in the middle of a sell: skipped, the sale counts", function(c)
  local fm, world, h = G.fresh("kill")
  G.prepare(fm, "clean")
  world.reply["sell 4100000012"] = function(cmd)
    -- the kill's lines (tags included) arrive first, then the sale
    for _, l in ipairs(KILL) do
      local id = string.match(l, "^{invitem}(%d+),")
      if id then table.insert(world.rows, 1, (string.gsub(l, "^{invitem}", ""))) end
    end
    return table.concat(KILL, "\n") .. "\n" .. world.default(cmd)
  end
  world.reply["sell 4100000013"] = function(cmd)
    -- ... and after the sale's line, before its prompt
    local text = world.default(cmd)
    return (string.gsub(text, "\n\n", "\n" .. CORPSE_SAC .. "\n", 1))
  end
  confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013", "sell 4100000029" })
  c.truthy(G.has(fm, "Sold 4 items for 29 gold"), G.out(fm))
  c.eq(string.find(G.out(fm), "Stopped", 1, true), nil)
  local log = G.readFile(h .. "/aard-scripts-data/actions.log")
  c.truthy(string.find(log, "IGNORED autosacrifice (the earth covered corpse of a lizardman hunter): " .. CORPSE_SAC, 1, true), log)
  c.truthy(string.find(log, "IGNORED kill: A lizardman hunter is DEAD!!", 1, true), log)
  -- the looted spear and belt are in the model (their tags), never planned as targets
  c.eq(fm.env.aard.api.location(4002503233), "carried")
end)

T.test("dispose: the corpse's autosacrifice line is never the item's sacrifice reply (matched by name)", function(c)
  local fm, world = G.fresh("corpse")
  G.prepare(fm, "dispose")
  -- the boots: the corpse line first, then the boots' own reply
  world.reply["sacrifice 4100000015"] = function(cmd)
    return CORPSE_SAC .. "\n" .. world.default(cmd)
  end
  -- the box: ONLY the corpse line and a prompt: not a reply for the box
  world.reply["sacrifice 4100000017"] = function()
    world.floor = nil
    return P .. CORPSE_SAC .. "\n" .. P
  end
  confirm(fm)
  c.eq(G.mutating(fm), { "drop 4100000015", "sacrifice 4100000015", "drop 4100000017", "sacrifice 4100000017" })
  c.truthy(G.has(fm, "Dropped and sacrificed:\n  Aylorian Academy training boots (id 4100000015)\n"), G.out(fm))
  c.truthy(G.has(fm, "a mystery box (id 4100000017): no reply within 3 s after 'sacrifice 4100000017' "
    .. "-- DROPPED, it may still be on the floor (check `look`)"), G.out(fm))
  c.eq(string.find(G.out(fm), "sacrificed for 13 gold", 1, true), nil, "the corpse's gold is not the box's")
end)

T.test("a missing confirmation goes to drift.log and actions.log, never stops the run", function(c)
  local fm, world, h = G.fresh("noconfirm", { tags = false })
  G.prepare(fm, "clean")
  confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013", "sell 4100000029" })
  c.truthy(G.has(fm, "Sold 4 items for 29 gold"), G.out(fm))
  c.truthy(G.has(fm, "verified: the inventory matches the result above"), G.out(fm))
  local drift = G.readFile(h .. "/aard-scripts-data/drift.log") or ""
  c.truthy(string.find(drift, "sell 4100000011 (a bright red ball): the reply said sold, but no {invmon}3 "
    .. "(removed from inventory) arrived", 1, true), drift)
  local log = G.readFile(h .. "/aard-scripts-data/actions.log")
  c.truthy(string.find(log, "CONFIRM sell 4100000011", 1, true), log)
  local _ = world
end)

T.test("a refused sale that still produced {invmon}3 is logged as a mismatch", function(c)
  local fm, world, h = G.fresh("mismatch", { tags = false })
  world.refuse["4100000029"] = true
  G.prepare(fm, "clean")
  world.reply["sell 4100000029"] = function(cmd) return "{invmon}3,4100000029,-1,-1\n" .. world.default(cmd) end
  for _, id in ipairs({ "4100000011", "4100000012", "4100000013" }) do
    world.reply["sell " .. id] = function(cmd) return "{invmon}3," .. id .. ",-1,-1\n" .. world.default(cmd) end
  end
  confirm(fm)
  c.truthy(G.has(fm, "Refused by the shop (1;"), G.out(fm))
  local drift = G.readFile(h .. "/aard-scripts-data/drift.log") or ""
  c.truthy(string.find(drift, "{invmon}3 arrived although the shop refused", 1, true), drift)
end)

T.test("keep: the {invitem} row with K confirms it; tags never reach the reply", function(c)
  local fm = G.fresh("keep")
  fm:input("invclean plan")
  fm:run()
  fm:input("invclean keep 4100000011")
  fm:run()
  c.eq(G.mutating(fm), { "keep 4100000011" })
  c.truthy(G.has(fm, "Kept:\n  a bright red ball (id 4100000011)\n"), G.out(fm))
  c.eq(fm.env.aard.engine.drifts, 0)
  c.eq(fm.env.aard.api.item(4100000011).flagString, "K", "the model has the K flag from the tag")
end)
