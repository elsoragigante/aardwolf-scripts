-- Ported from aard-invclean 0.5.0 (tests/test_itemdata.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.itemdata against the fixtures.
local T = require("testlib")
local itemdata = require("aard.itemdata")

-- id, flags, type, level, timer, clean name
local function summary(items)
  local out = {}
  for i, it in ipairs(items) do
    out[i] = { it.id, it.flagString, it.type, it.level, it.timer, it.name }
  end
  return out
end

T.test("01 {invdata}: 12 rows, full table", function(c)
  local p = itemdata.parse(T.fixture("01_batch_listing.txt"))
  local b = itemdata.find(p, "invdata", nil)
  c.truthy(b, "block found")
  c.eq(b.closed, true)
  c.eq(#b.items, 12)
  c.eq(summary(b.items), {
    { 3997374231, "NK", 6, 1, -1, "Daily Blessing Campaign Reset Token" },
    { 3997374230, "NK", 6, 1, -1, "Daily Blessing Reset Token" },
    { 3984231587, "GH", 8, 1, -1, "(!(Griffon's Blood)!)" },
    { 3889210617, "", 15, 1, -1, "Aylorian Academy canoe" },
    { 3935674519, "", 14, 1, -1, "Master of Riddles" },
    { 3935694769, "", 14, 1, -1, "Master of Riddles" },
    { 3887193971, "GH", 11, 1, -1, "Vladia's Shopping Bag" },
    { 3887164454, "H", 8, 1, -1, "Academy Black Lotus Potion" },
    { 3887164453, "H", 8, 1, -1, "Academy Black Lotus Potion" },
    { 3887164451, "H", 8, 1, -1, "Academy Refresh Potion" },
    { 3887164450, "H", 8, 1, -1, "Academy Healing Potion" },
    { 3887164449, "H", 8, 1, -1, "Academy Healing Potion" },
  })
  local byType = {}
  for _, it in ipairs(b.items) do byType[it.type] = (byType[it.type] or 0) + 1 end
  c.eq(byType, { [6] = 2, [8] = 6, [11] = 1, [14] = 2, [15] = 1 })
  local first = b.items[1]
  c.eq(first.flags, { N = true, K = true })
  c.eq(first.rawName, "@WDaily Blessing @CCampaign Reset Token@w")
  c.eq(first.typeName, "Treasure")
  c.eq(first.unique, 1)
  c.eq(first.wearloc, -1)
  c.eq(first.containerId, nil)
  c.eq(b.items[7].typeName, "Container")
  c.eq(p.notes, {})
end)

T.test("01 {keyring}: 6 rows with timers; opening tag after a prompt", function(c)
  local p = itemdata.parse(T.fixture("01_batch_listing.txt"))
  local b = itemdata.find(p, "keyring", nil)
  c.truthy(b, "keyring block")
  c.eq(#b.items, 6)
  local timers = {}
  for i, it in ipairs(b.items) do timers[i] = it.timer end
  c.eq(timers, { 1194215, 1194239, 655771, 656512, 656704, 657531 })
  c.eq(b.items[3].name, "a gate key")
  c.eq(b.items[3].level, 5)
  c.eq(b.items[6].flags, { G = true, H = true })
  for _, it in ipairs(b.items) do c.eq(it.typeName, "Key") end
end)

T.test("02 {invdata 3887193971}: 6 rows in the bag, color codes and || in a name", function(c)
  local p = itemdata.parse(T.fixture("02_batch_details.txt"))
  c.eq(itemdata.find(p, "invdata", nil), nil, "no top-level block")
  local b = itemdata.find(p, "invdata", 3887193971)
  c.truthy(b, "container block")
  c.eq(#b.items, 6)
  for _, it in ipairs(b.items) do c.eq(it.containerId, 3887193971) end
  local bus = b.items[1]
  c.eq(bus.rawName, "@x226x|| @x048A MAGIC SCHOOL BUS @x226||x@w")
  c.eq(bus.name, "x|| A MAGIC SCHOOL BUS ||x")
  c.eq(bus.flags, { N = true, G = true, H = true })
  c.eq(bus.type, 20)
  c.eq(bus.typeName, "Portal")
  c.eq(b.items[3].name, "a fishing permit")
  c.eq(b.items[3].level, 10)
  c.eq(b.items[5].name, "an Aardwolf Newbie Guide - Unedited (type read newguide)")
end)

T.test("04 {invdata}: 28 rows, same-name items stay separate", function(c)
  local b = itemdata.find(itemdata.parse(T.fixture("04_post_hunt_listing.txt")), "invdata")
  c.eq(#b.items, 28)
  local blouses = 0
  for _, it in ipairs(b.items) do
    if it.name == "a smart blouse" then
      blouses = blouses + 1
      c.eq(it.level, 27)
      c.eq(it.type, 7)
    end
  end
  c.eq(blouses, 3)
end)

T.test("07 {invdata}: 13 rows, K flags", function(c)
  local b = itemdata.find(itemdata.parse(T.fixture("07_unkept_and_boots_refusal.txt")), "invdata")
  c.eq(#b.items, 13)
  local kept = {}
  for _, it in ipairs(b.items) do
    if it.flags.K then kept[#kept + 1] = it.name end
  end
  c.eq(kept, {
    "Daily Blessing Campaign Reset Token", "Daily Blessing Reset Token",
    "(!(Griffon's Blood)!)", "Aylorian Academy canoe", "Master of Riddles", "Master of Riddles",
    "Vladia's Shopping Bag", "Academy Black Lotus Potion", "Academy Black Lotus Potion",
    "Academy Refresh Potion", "Academy Healing Potion", "Academy Healing Potion",
  })
  c.eq(b.items[1].name, "Aylorian Academy training boots")
  c.eq(b.items[1].flags.K, nil)
end)

T.test("parseLine: commas in a name, bad rows", function(c)
  local it = itemdata.parseLine("123,K,a sword, sharp, shiny,5,5,0,-1,300")
  c.eq(it.name, "a sword, sharp, shiny")
  c.eq(it.level, 5)
  c.eq(it.timer, 300)
  c.eq(itemdata.parseLine("1,2,3"), nil)
  c.eq(itemdata.parseLine("abc,,x,1,1,0,-1,-1"), nil)
  c.eq(itemdata.parseLine("1,,x,1,one,0,-1,-1"), nil)
  c.eq(itemdata.parseLine(nil), nil)
  c.eq(itemdata.parseLine("1,,x,1,99,0,-1,-1").typeName, "Type 99")
end)

T.test("parseTag", function(c)
  c.eq(itemdata.parseTag("{invdata}"), { kind = "invdata" })
  c.eq(itemdata.parseTag("{invdata 3887193971}"), { kind = "invdata", containerId = 3887193971 })
  c.eq(itemdata.parseTag("[833/833hp 609/609mn 957/957mv 0qt 954tnl] > {keyring}"), { kind = "keyring" })
  c.eq(itemdata.parseTag("{/keyring}"), { kind = "keyring", closing = true })
  c.eq(itemdata.parseTag("{eqdata}"), { kind = "eqdata" })
  c.eq(itemdata.parseTag("say {invdata}"), nil)
end)

T.test("malformed input: no throw, notes", function(c)
  local p = itemdata.parse("{invdata}\n1,,a,1,1,0,-1,-1\ngarbage\n")
  c.eq(#p.blocks, 1)
  c.eq(p.blocks[1].closed, false)
  c.eq(#p.blocks[1].items, 1)
  c.eq(#p.notes, 2)
  local q = itemdata.parse({ 42, false })
  c.eq(#q.blocks, 0)
  c.eq(#itemdata.parse(nil).blocks, 0)
  local e = itemdata.parse("{eqdata}\n{/eqdata}")
  c.eq(itemdata.find(e, "eqdata").items, {})
end)
