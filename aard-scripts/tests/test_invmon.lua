local T = require("testlib")
local util = require("aard.util")
local invmon = require("aard.invmon")
local model = require("aard.model")
local seed = require("seed")
local world = require("world")

local BAG, POTION, SHIELD, KEY = seed.BAG, seed.POTION, seed.SHIELD, seed.KEY

T.test("parse: invmon, invitem, malformed, several on a line", function(c)
  c.eq(invmon.parse("{invmon}6,3887164451,3887193971,-1"), { { kind = "invmon", action = 6,
    id = 3887164451, containerId = 3887193971, wearloc = -1, text = "{invmon}6,3887164451,3887193971,-1" } })
  local it = invmon.parse("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1")
  c.eq({ it[1].kind, it[1].row.id, it[1].row.flagString, it[1].text }, { "invitem", POTION, "KH",
    "{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1" })
  c.eq(invmon.parse("{invmon}6,1,2")[1].kind, "malformed")
  c.eq(invmon.parse("{invmon}x,1,2,3")[1].kind, "malformed")
  c.eq(invmon.parse("{invitem}not,a,row")[1].kind, "malformed")
  local two = invmon.parse("{invmon}6,1,2,-1{invmon}5,1,2,-1")
  c.eq({ #two, two[1].action, two[2].action }, { 2, 6, 5 })
  c.eq(invmon.parse("You put a potion into a bag."), {})
end)

-- Replay invmon_01 line by line, checking the model at each step.
T.test("invmon_01 replay: put/get/keep/unkeep/remove/wear in the captured order", function(c)
  local w = seed.world()
  local m = w.engine.model
  local lines = util.toLines(T.fixture("invmon_01_put_get_keep_wear.txt"))
  local function feedTo(n)
    while (w.fed or 0) < n do
      w.fed = (w.fed or 0) + 1
      w:line(lines[w.fed])
    end
  end
  local g0, gg0 = m.generation, m.gearGeneration
  c.eq({ m:get(POTION).flagString, model.location(m:get(POTION)) }, { "H", "carried" })

  feedTo(2)
  c.eq(w.engine.toggle.state, "on", "the user's own toggle is noticed")
  c.eq(w.screen[2].action, "keep", "a toggle reply the user caused stays on screen")

  feedTo(6)   -- {invmon}6: put into the bag (tag BEFORE the message)
  local p = m:get(POTION)
  c.eq({ model.location(p), p.containerId, p.flagString, p.dirty }, { "bag", BAG, "H", false })
  feedTo(11)  -- {invmon}5: get from the bag
  p = m:get(POTION)
  c.eq({ model.location(p), p.containerId, p.flagString, p.dirty }, { "carried", nil, "H", false })
  c.eq({ m.generation, m.gearGeneration }, { g0 + 2, gg0 }, "put/get: generation only")

  feedTo(26)  -- keep, message lines only so far
  c.eq(m:get(POTION).flagString, "H")
  feedTo(27)  -- {invitem} KH
  p = m:get(POTION)
  c.eq({ p.flagString, p.flags.K, p.source, p.rawName }, { "KH", true, "invitem", "@CAcademy Refresh Potion@w" })
  feedTo(32)  -- {invitem} H
  p = m:get(POTION)
  c.eq({ p.flagString, p.flags.K }, { "H", nil })
  c.eq(m.gearGeneration, gg0, "keep/unkeep: not gear")

  feedTo(36)  -- {invmon}1 before "You stop using"
  local s = m:get(SHIELD)
  c.eq({ s.wearloc, model.location(s) }, { -1, "carried" })
  c.eq(m.gearGeneration, gg0 + 1)
  feedTo(44)  -- "You wear ..." BEFORE its tag: nothing yet
  c.eq(m:get(SHIELD).wearloc, -1)
  feedTo(45)
  c.eq({ m:get(SHIELD).wearloc, model.location(m:get(SHIELD)) }, { 23, "worn" })
  c.eq(m.gearGeneration, gg0 + 2)

  feedTo(#lines)
  c.eq(w.engine.toggle.state, "off")
  c.eq(w.engine.invmon.applied, 6)
  c.eq(m.uncertain, false)
  c.eq(#m:dirtyItems(), 0)
  c.eq(w.sent, {}, "replaying events sends nothing")

  -- Screen: exactly the six tag lines are deleted; every message stays.
  local deleted = {}
  for i, s2 in ipairs(w.screen) do
    if s2.action == "delete" then deleted[#deleted + 1] = i end
    if s2.action ~= "keep" then
      c.truthy(string.find(s2.line, "^{inv") ~= nil, "only tags are touched: " .. s2.line)
    end
  end
  c.eq(deleted, { 6, 11, 27, 32, 36, 45 })
end)

T.test("wear with the tag BEFORE the message, remove with the tag AFTER (synthetic order)", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invmon}1,4000542723,-1,23")
  w:line("You stop using [[a make-shift shield]] as a shield.")
  c.eq(m:get(SHIELD).wearloc, -1)
  w:line("You stop using [[a make-shift shield]] as a shield.")
  w:line("{invmon}2,4000542723,-1,23")
  c.eq(m:get(SHIELD).wearloc, 23)
end)

T.test("container moves never touch flags or mark dirty (confirmed in the game)", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1")
  w:line("{invmon}6,3887164451,3887193971,-1")
  c.eq({ m:get(POTION).flagString, m:get(POTION).dirty, m:get(POTION).containerId }, { "KH", false, BAG })
  w:line("{invmon}5,3887164451,3887193971,-1")
  c.eq({ m:get(POTION).flagString, m:get(POTION).dirty, m:get(POTION).containerId }, { "KH", false, nil })
end)

---------------------------------------------------------------------------
-- SYNTHETIC events: none of these has been seen in the game yet. The tag
-- format is the one help invmon documents and invmon_01 shows.

T.test("SYNTHETIC 3 (removed from inventory) and 7 (consumed) delete the item, also from a bag", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invmon}3,3887164451,-1,-1")
  c.eq(m:get(POTION), nil)
  w:line("{invmon}7,3984220121,-1,-1")   -- the entry pass, inside the bag
  c.eq(m:get(3984220121), nil)
  c.eq(#m:contents(BAG), 5)
  w:line("{invmon}3,3887193971,-1,-1")   -- the bag itself: its contents go too
  c.eq(#m:contents(BAG), 0)
  w:line("{invmon}3,123,-1,-1")          -- unknown id: nothing to do
  c.eq(m.uncertain, false)
  c.eq(m.needsRefresh, false)
end)

-- REAL (invmon_02_loot_pickup.txt): each looted item prints {invitem}<row>
-- THEN {invmon}4, both BEFORE "You get ... from the corpse".
T.test("invmon_02 replay: two looted items; gear changes; the autosacrifice line changes nothing", function(c)
  local w = seed.world()
  local m = w.engine.model
  local g, gg = m.generation, m.gearGeneration
  local lines = util.toLines(T.fixture("invmon_02_loot_pickup.txt"))
  for i = 1, 10 do w:line(lines[i]) end
  local spear, belt = m:get(4002503233), m:get(4002503232)
  c.eq({ spear.name, spear.level, spear.type, spear.dirty, spear.source, model.location(spear) },
    { "Jagged Bone Spear", 23, 5, false, "invitem", "carried" })
  c.eq({ belt.name, belt.type, belt.dirty, model.location(belt) }, { "Fish Bone Belt", 7, false, "carried" })
  c.eq({ m.generation, m.gearGeneration }, { g + 2, gg + 2 }, "two wearable adds; the confirmations change nothing")
  local g2 = m.generation
  for i = 11, #lines do w:line(lines[i]) end
  w:run()
  c.eq(m.generation, g2, "the 'You get' messages and the corpse autosacrifice change nothing")
  c.eq({ m.needsRefresh, #m:dirtyItems(), m.uncertain }, { false, 0, false })
  c.eq(w.sent, {})
  c.eq(w.engine.invmon.applied, 4)
  -- Exactly lines 7-10 (the tags) are hidden.
  for i, s2 in ipairs(w.screen) do
    c.eq(s2.action, (i >= 7 and i <= 10) and "delete" or "keep", "line " .. i)
  end
  local ev = w.engine.invmon:recent(4)
  c.truthy(string.find(ev[2].note, "confirmed", 1, true), tostring(ev[2].note))
end)

T.test("loot of a non-wearable item does not change gearGeneration (synthetic row in the real order)", function(c)
  local w = seed.world()
  local m = w.engine.model
  local g, gg = m.generation, m.gearGeneration
  w:line("{invitem}4002503240,,a fish head,1,14,0,-1,-1")
  w:line("{invmon}4,4002503240,-1,-1")
  w:run()
  c.eq({ m.generation, m.gearGeneration, m:get(4002503240).dirty }, { g + 1, gg, false })
end)

T.test("SYNTHETIC the other order: {invmon}4 first, then its {invitem}", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invmon}4,555,-1,-1")
  c.eq({ m:get(555).dirty, m:get(555).source }, { true, "event" })
  w:line("{invitem}555,,a bright red ball,5,10,0,-1,-1")
  w:run()
  local it = m:get(555)
  c.eq({ it.name, it.dirty, it.source, model.location(it) }, { "a bright red ball", false, "invitem", "carried" })
  c.eq(m.needsRefresh, false)
  c.eq(w.sent, {})
end)

T.test("SYNTHETIC an {invitem} row for a new id without its {invmon}4: dirty, refreshed", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invitem}556,,a bright blue ball,5,10,0,-1,-1")
  c.eq(m:get(556).dirty, false)
  w:advance(2.5)
  c.eq({ m:get(556).dirty, m.needsRefresh }, { true, true })
  w:run()
  c.eq(w.sent, { "invdata" })
  c.eq(m:get(556), nil, "not in the fresh invdata: gone")
  c.eq(w.engine.drifts, 0, "a dirty item is no drift")
end)

T.test("an {invitem} for a KNOWN id (keep/unkeep) needs no confirmation", function(c)
  local w = seed.world()
  w:line("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1")
  w:run()
  c.eq({ w.engine.model:get(seed.POTION).dirty, w.sent }, { false, {} })
end)

T.test("SYNTHETIC 4 without an {invitem}: dirty, needs refresh, refreshed with one invdata", function(c)
  local w = seed.world()
  local m = w.engine.model
  local r = seed.responses()
  -- The refresh's invdata now holds the new item.
  w.responses["invdata"] = string.gsub(r["invdata"], "{/invdata}", "557,,a bright green ball,5,10,0,-1,-1\n{/invdata}")
  w:line("{invmon}4,557,-1,-1")
  w:advance(2.5)   -- invitemWaitSec = 2
  c.eq({ m:get(557).dirty, m.needsRefresh }, { true, true })
  w:run()           -- refreshDelaySec = 3, then invdata
  c.eq(w.sent, { "invdata" })
  c.eq({ m:get(557).name, m:get(557).dirty, m.needsRefresh }, { "a bright green ball", false, false })
  c.eq(w.engine.drifts, 0, "a dirty stub being filled in is no drift")
end)

T.test("SYNTHETIC 4 without an {invitem}, autoRefresh off: stays dirty, nothing sent", function(c)
  local w = seed.world{ config = { autoRefresh = false } }
  w:line("{invmon}4,558,-1,-1")
  w:run()
  c.eq({ w.engine.model:get(558).dirty, w.engine.model.needsRefresh }, { true, true })
  c.eq(w.sent, {})
end)

T.test("SYNTHETIC 9 (into the vault) and 10 (out of the vault)", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invmon}9,3887164451,-1,-1")
  c.eq(m:get(POTION), nil)
  c.eq(m.vault[POTION].name, "Academy Refresh Potion")
  w:line("{invmon}10,3887164451,-1,-1")
  c.eq({ m:get(POTION).name, model.location(m:get(POTION)) }, { "Academy Refresh Potion", "carried" })
  w:line("{invitem}3887164451,H,Academy Refresh Potion,1,8,0,-1,-1")
  w:run()
  c.eq({ m:get(POTION).dirty, m.vault[POTION] }, { false, nil })
  c.eq(w.sent, {})
end)

T.test("SYNTHETIC 11 (onto the keyring) and 12 (off it)", function(c)
  local w = seed.world()
  local m = w.engine.model
  w:line("{invmon}12,4000542722,-1,-1")
  c.eq(model.location(m:get(KEY)), "carried")
  c.eq(m:get(KEY).timerAt ~= nil, true, "the timer survives the move")
  w:line("{invmon}11,4000542722,-1,-1")
  c.eq(model.location(m:get(KEY)), "keyring")
  c.eq(m:get(KEY).dirty, false)
end)

T.test("SYNTHETIC unknown action code: logged, model uncertain; next verify rescans", function(c)
  local w = seed.world()
  local m = w.engine.model
  local d = w:line("{invmon}8,3887164451,-1,-1")
  c.eq(m.uncertain, true)
  c.truthy(string.find(m.uncertainWhy, "unknown invmon action 8", 1, true))
  c.eq(d.action, "delete", "a well-formed tag is hidden even when its action is unknown")
  local rep
  w.engine:verify(function(r) rep = r end)
  w:run()
  c.eq(rep.rescanned, true)
  c.eq(w.sent, { "invdata", "eqdata", "keyring data", "invdata 4001805053", "invdata 3887193971" })
  c.eq(m.uncertain, false)
end)

T.test("SYNTHETIC malformed tags: uncertain, left on screen", function(c)
  local w = seed.world()
  local d = w:line("{invmon}6,3887164451")
  c.eq(d.action, "keep")
  c.eq(w.engine.model.uncertain, true)
  w = seed.world()
  d = w:line("{invitem}3887164451,KH")
  c.eq(d.action, "keep")
  c.eq(w.engine.model.uncertain, true)
end)

T.test("SYNTHETIC events for an id the model does not know: stub, dirty, refresh", function(c)
  local w = seed.world()
  local m = w.engine.model
  local resp = seed.responses()
  w.responses["invdata 3887193971"] = string.gsub(resp["invdata 3887193971"], "{/invdata}",
    "600,,a mystery pebble,1,10,0,-1,-1\n{/invdata}")
  w:line("{invmon}6,600,3887193971,-1")
  local it = m:get(600)
  c.eq({ it.dirty, it.source, model.location(it), it.containerId }, { true, "event", "bag", BAG })
  c.eq(m.needsRefresh, true)
  w:run()
  c.eq(w.sent, { "invdata 3887193971" }, "only the bag is re-read")
  c.eq({ m:get(600).name, m:get(600).dirty }, { "a mystery pebble", false })
  -- Worn unknown -> eqdata.
  w.sent = {}
  w:line("{invmon}2,601,-1,5")
  w:run()
  c.eq(w.sent, { "eqdata" })
  c.eq(m:get(601), nil, "not in eqdata: the stub goes")
end)

T.test("events log: kept, newest last; aard events shows the last 20", function(c)
  local w = seed.world()
  for i = 1, 25 do
    w:line(i % 2 == 1 and "{invmon}6,3887164451,3887193971,-1" or "{invmon}5,3887164451,3887193971,-1")
  end
  local recent = w.engine.invmon:recent(20)
  c.eq(#recent, 20)
  c.eq(recent[20].action, 6)
  c.truthy(string.find(invmon.describe(recent[20]), "6 put into container", 1, true))
  c.truthy(string.find(invmon.describe(recent[20]), "Academy Refresh Potion", 1, true))
end)
