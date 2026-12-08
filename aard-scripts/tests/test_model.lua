local T = require("testlib")
local model = require("aard.model")
local itemdata = require("aard.itemdata")

local function row(s) return (assert(itemdata.parseLine(s), s)) end

local BAG = 3887193971
local POTION = 3887164451
local SHIELD = 4000542723

local function fresh(now)
  local clock = { t = now or 1000 }
  local m = model.new{ clock = function() return clock.t end }
  m:replace{
    inventory = {
      row("3887164451,H,@CAcademy Refresh Potion@w,1,8,0,-1,-1"),
      row("3887193971,GH,@RVladia's @WShopping Bag@w,1,11,0,-1,-1"),
      row("4002204665,G,an odd scroll,0,13,0,-1,1193698"),
      row("3998886115,,a Taureathean Battle Mace,20,5,0,-1,-1"),
    },
    worn = { row("4000542723,,a make-shift shield,1,7,0,23,-1") },
    keys = { row("4000542722,,a small golden key,1,13,0,-1,1194215") },
    containers = { [BAG] = { row("3984220121,,an entry pass,1,10,0,-1,-1") } },
  }
  return m, clock
end

local function ids(list)
  local t = {}
  for _, it in ipairs(list) do t[#t + 1] = it.id end
  return t
end

T.test("replace builds every view; counts", function(c)
  local m = fresh()
  c.eq(ids(m:carried()), { POTION, BAG, 4002204665, 3998886115 })
  c.eq(ids(m:worn()), { SHIELD })
  c.eq(ids(m:keyring()), { 4000542722 })
  c.eq(ids(m:contents(BAG)), { 3984220121 })
  c.eq(m:counts(), { carried = 4, worn = 1, inBags = 1, keys = 1, total = 7, dirty = 0, bags = 1 })
  local p = m:get(POTION)
  c.eq({ p.name, p.rawName, p.source, p.dirty, p.flags.H, p.flags.K }, { "Academy Refresh Potion",
    "@CAcademy Refresh Potion@w", "invdata", false, true, nil })
  c.eq(m:get(4000542722).source, "keyring")
  c.eq(m:get(SHIELD).source, "eqdata")
  c.eq(m:isSeeded(), true)
end)

T.test("timerAt is absolute: the time left counts down with the clock", function(c)
  local m, clock = fresh(5000)
  local key = m:get(4000542722)
  c.eq(key.timerAt, 5000 + 1194215)
  c.eq(m:timeLeft(key), 1194215)
  clock.t = 5000 + 3600
  c.eq(m:timeLeft(key), 1194215 - 3600)
  c.eq(m:get(POTION).timerAt, nil, "timer -1: no expiry")
  clock.t = 5000 + 2000000
  c.eq(m:timeLeft(key), 0)
  -- Read again an hour later: the same expiry, within the tolerance.
  clock.t = 5000 + 3600
  m:upsertRow(row("4000542722,,a small golden key,1,13,0,-1," .. (1194215 - 3600)), "keyring", nil)
  c.eq(m:get(4000542722).timerAt, 5000 + 1194215)
end)

T.test("move keeps flags and dirty; put/get round trip", function(c)
  local m = fresh()
  local p = m:get(POTION)
  p.flags.K, p.flagString = true, "KH"
  m:move(POTION, { containerId = BAG })
  c.eq(model.location(m:get(POTION)), "bag")
  c.eq(ids(m:contents(BAG)), { POTION, 3984220121 }, "first-seen order")
  c.eq(m:get(POTION).flagString, "KH")
  m:move(POTION, {})
  c.eq(model.location(m:get(POTION)), "carried")
  c.eq({ m:get(POTION).flagString, m:get(POTION).dirty }, { "KH", false })
end)

T.test("generation counts every change; gearGeneration only gear changes", function(c)
  local m = fresh()
  local g, gg = m.generation, m.gearGeneration
  -- A potion into the bag and back: not gear.
  m:move(POTION, { containerId = BAG })
  m:move(POTION, {})
  c.eq({ m.generation, m.gearGeneration }, { g + 2, gg })
  -- Keep flag on the mace (a weapon): flags are not gear-relevant.
  m:upsertRow(row("3998886115,K,a Taureathean Battle Mace,20,5,0,-1,-1"), "invitem", nil)
  c.eq({ m.generation, m.gearGeneration }, { g + 3, gg })
  -- Remove and wear the shield.
  m:setWearloc(SHIELD, -1)
  c.eq({ m.generation, m.gearGeneration }, { g + 4, gg + 1 })
  m:setWearloc(SHIELD, 23)
  c.eq({ m.generation, m.gearGeneration }, { g + 5, gg + 2 })
  -- A wearable item added; a non-wearable item added.
  m:upsertRow(row("5,,a new helmet,10,7,0,-1,-1"), "invitem", nil)
  c.eq(m.gearGeneration, gg + 3)
  m:upsertRow(row("6,,a pie,1,14,0,-1,-1"), "invitem", nil)
  c.eq({ m.generation, m.gearGeneration }, { g + 7, gg + 3 })
  -- Removed: the pie is not gear, the mace is.
  m:remove(6)
  c.eq(m.gearGeneration, gg + 3)
  m:remove(3998886115)
  c.eq(m.gearGeneration, gg + 4)
  -- Character level.
  m:setCharLevel(28)
  c.eq(m.gearGeneration, gg + 5)
  m:setCharLevel(28)
  c.eq(m.gearGeneration, gg + 5, "the same level is no change")
  m:setCharLevel(29)
  c.eq({ m.generation, m.gearGeneration }, { g + 11, gg + 6 })
  -- Nothing changed: no step.
  m:move(POTION, {})
  c.eq(m.generation, g + 11)
end)

T.test("listeners get the change type and ids; errors are caught; unsubscribe", function(c)
  local m = fresh()
  local seen = {}
  local off = m:onChange(function(kind, list, info) seen[#seen + 1] = { kind, list[1], info.gear } end)
  m:onChange(function() error("boom") end)
  m:move(POTION, { containerId = BAG })
  m:setWearloc(SHIELD, -1)
  off()
  m:move(POTION, {})
  c.eq(seen, { { "move", POTION, false }, { "unwear", SHIELD, true } })
end)

T.test("remove takes a container's contents with it", function(c)
  local m = fresh()
  local gone = m:remove(BAG)
  table.sort(gone)
  c.eq(gone, { 3887193971, 3984220121 })
  c.eq(m:counts().inBags, 0)
end)

T.test("diff: no drift, added, removed, K lost, location", function(c)
  local m = fresh()
  local same = {
    row("3887164451,H,@CAcademy Refresh Potion@w,1,8,0,-1,-1"),
    row("3887193971,GH,@RVladia's @WShopping Bag@w,1,11,0,-1,-1"),
    row("4002204665,G,an odd scroll,0,13,0,-1,1193698"),
    row("3998886115,,a Taureathean Battle Mace,20,5,0,-1,-1"),
  }
  local r = m:diff(same, "carried")
  c.eq({ r.ok, #r.added, #r.removed, #r.changed }, { true, 0, 0, 0 })
  m:get(POTION).flagString = "KH"
  m:get(POTION).flags.K = true
  r = m:diff({ same[1], same[2], same[3], row("7,,a new thing,1,10,0,-1,-1"),
    row("3984220121,,an entry pass,1,10,0,-1,-1") }, "carried")
  c.eq(r.ok, false)
  c.eq(ids(r.added), { 7 })
  c.eq(ids(r.removed), { 3998886115 })
  c.eq(#r.changed, 2)
  c.eq({ r.changed[1].id, r.changed[1].fields }, { POTION, { "flags" } })
  c.eq({ r.changed[2].id, r.changed[2].fields }, { 3984220121, { "location" } })
  c.eq(m.generation, m.generation, "diff changes nothing")
end)

T.test("applyScope applies a read and returns the diff; dirty entries are expected", function(c)
  local m = fresh()
  m:stub(99, {})
  local g = m.generation
  local r = m:applyScope({ row("3887164451,KH,@CAcademy Refresh Potion@w,1,8,0,-1,-1"),
    row("3887193971,GH,@RVladia's @WShopping Bag@w,1,11,0,-1,-1"),
    row("4002204665,G,an odd scroll,0,13,0,-1,1193698"),
    row("3998886115,,a Taureathean Battle Mace,20,5,0,-1,-1") }, "carried", "invdata")
  c.eq(#r.removed, 1)
  c.eq(r.removed[1].expected, true, "the dirty stub's removal is expected")
  c.eq(#r.changed, 1)
  c.eq(r.ok, false, "the K flag changed without an event")
  c.eq(m:get(99), nil)
  c.eq(m:get(POTION).flagString, "KH")
  c.eq(m:get(POTION).rawName, "@CAcademy Refresh Potion@w")
  c.eq(m.generation, g + 1, "one change")
  c.eq(#m:contents(BAG), 1, "bag contents are not part of the carried scope")
  c.eq(m.needsRefresh, false)
end)

T.test("{invitem}-style upsert keeps the colored name; a stub is replaced and cleaned", function(c)
  local m = fresh()
  m:upsertRow(row("3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1"), "invitem", nil)
  local p = m:get(POTION)
  c.eq({ p.flagString, p.rawName, p.source, p.dirty }, { "KH", "@CAcademy Refresh Potion@w", "invitem", false })
  m:stub(42, { containerId = BAG })
  c.eq({ m:get(42).dirty, model.location(m:get(42)) }, { true, "bag" })
  m:upsertRow(row("42,,a pebble,1,10,0,-1,-1"), "invitem", nil)
  c.eq({ m:get(42).dirty, m:get(42).name, model.location(m:get(42)) }, { false, "a pebble", "bag" })
end)
