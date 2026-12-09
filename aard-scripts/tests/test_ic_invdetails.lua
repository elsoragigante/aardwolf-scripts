-- Ported from aard-invclean 0.5.0 (tests/test_invdetails.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.invdetails against fixtures 02, 05 and 08.
local T = require("testlib")
local invdetails = require("aard.ic_invdetails")

local function byId(items)
  local t = {}
  for _, it in ipairs(items) do t[it.id] = it end
  return t
end

T.test("all invdetails blocks in 02, 05, 08 parse cleanly", function(c)
  local counts = { ["02_batch_details.txt"] = 7, ["05_loot_invdetails.txt"] = 6,
    ["08_boots_disposal.txt"] = 1 }
  for name, n in pairs(counts) do
    local r = invdetails.parse(T.fixture(name))
    c.eq(#r.items, n, name)
    c.eq(r.notes, {}, name .. " notes")
    for _, it in ipairs(r.items) do
      c.eq(it.fieldCount, 14, name .. " fields " .. tostring(it.id))
      c.eq(it.notes, {}, name .. " item notes")
      c.truthy(it.id and it.level and it.typeName and it.score, name .. " header")
    end
  end
end)

T.test("scores (field 14)", function(c)
  local items = byId(invdetails.parse(T.fixture("05_loot_invdetails.txt")).items)
  c.eq(items[4001833296].score, 10, "skirt")
  c.eq(items[4001829148].score, 30, "jacket")
  c.eq(items[4001833298].score, 5, "blouse")
  c.eq(items[4001833299].score, 0, "briefcase")
  c.eq(items[4001829150].score, 0, "dress shoes")
  local boots = invdetails.parse(T.fixture("08_boots_disposal.txt")).items[1]
  c.eq(boots.score, 10, "boots")
  c.eq(boots.flags, { "nosell", "auctioned", "v3" })
  c.eq(boots.flagSet.nosell, true)
  c.eq(boots.reserved1, "1")
  c.eq(boots.value, 0)
  c.eq(boots.wearloc, "feet")
  c.eq(boots.statmods, { { name = "Strength", value = 1 } })
end)

T.test("armor statmods and header fields", function(c)
  local items = byId(invdetails.parse(T.fixture("05_loot_invdetails.txt")).items)
  local jacket = items[4001829148]
  c.eq(jacket.level, 33)
  c.eq(jacket.typeName, "Armor")
  c.eq(jacket.value, 33)
  c.eq(jacket.weight, 50)
  c.eq(jacket.wearloc, "torso")
  c.eq(jacket.reserved1, "2")
  c.eq(jacket.statmods, { { name = "Constitution", value = 2 }, { name = "Hit points", value = 15 } })
  c.eq(jacket.stats["Hit points"], 15)
  local ball = items[4001813723]
  c.eq(ball.typeName, "Trash")
  c.eq(ball.wearloc, nil)
  c.eq(ball.reserved1, nil)
  c.eq(ball.statmods, {})
end)

T.test("02: key timer, treasure owner, container, food, potions", function(c)
  local items = byId(invdetails.parse(T.fixture("02_batch_details.txt")).items)
  local key = items[3992813839]
  c.eq(key.timerText, "Expires in 7 days and 14:08:31")
  c.eq(key.timer, 7 * 86400 + 14 * 3600 + 8 * 60 + 31)
  c.eq(key.flagSet.onkeyring, true)
  c.eq(key.level, 5)

  local token = items[3997374231]
  c.eq(token.owner, "Redmond")
  c.eq(token.fromclan, "The Wolf Administration")
  c.eq(#token.flags, 13)
  c.eq(token.flags[13], "luasec")
  c.eq(token.wearloc, "hold")

  local bag = items[3887193971]
  c.eq(#bag.container.raw, 7)
  c.eq(bag.container.raw, { 300, 20, 14, 6, 12, 7, 80 })
  c.eq(bag.container.capacity, 300)
  c.eq(bag.container.itemsInside, 6)
  c.eq(bag.container.weightPercent, 80)
  c.eq(bag.value, 2000)

  c.eq(items[3935674519].food.raw, 90)

  c.eq(items[3887164449].spells.spellNumbers, { 24, 24, 24 })
  c.eq(items[3887164449].spells.level, 20)
  c.eq(items[3887164449].spells.raw, { 1, 20, 24, 24, 24, 0, 0 })
  c.eq(items[3887164453].spells.spellNumbers, { 90, 90, 90 })
  c.eq(items[3984231587].spells.spellNumbers, { 48 })
  c.eq(items[3984231587].spells.level, 1)
  c.eq(items[3984231587].flagSet.searchable, true)
  c.eq(items[3887164449].flagSet.nosell, true)
end)

T.test("timerSeconds", function(c)
  c.eq(invdetails.timerSeconds("Expires in 1 day and 00:00:01"), 86401)
  c.eq(invdetails.timerSeconds("Expires in 01:02:03"), 3723)
  c.eq(invdetails.timerSeconds("Expires soon"), nil)
  c.eq(invdetails.timerSeconds(nil), nil)
  local h = invdetails.parseHeader("1|1|Key|1|1||v3|||Crumbles at dawn||||0")
  c.eq(h.timerText, "Crumbles at dawn")
  c.eq(h.timer, nil)
end)

T.test("unknown tags kept raw; malformed input never throws", function(c)
  local r = invdetails.parse("[833/833hp 609/609mn 957/957mv 0qt 954tnl] > {invdetails}\n"
    .. "{invheader}5|1|Wand|1|1|||||||||0\n{weapon}sword|33|slash\n{wand}1|2\n"
    .. "{statmod}broken\nnot a tag\n{/invdetails}")
  c.eq(#r.items, 1)
  local it = r.items[1]
  c.eq(it.id, 5)
  c.eq(it.other, { { tag = "weapon", body = "sword|33|slash" }, { tag = "wand", body = "1|2" },
    { tag = "statmod", body = "broken" } })
  c.eq(#it.notes, 1)
  local short = invdetails.parse("{invdetails}\n{invheader}5|1\n{/invdetails}").items[1]
  c.eq(short.id, 5)
  c.eq(short.score, nil)
  c.truthy(string.find(short.notes[1], "2 fields", 1, true), "field-count note")
  c.eq(#invdetails.parse(nil).items, 0)
  c.eq(#invdetails.parse({ {} }).items, 0)
  local open = invdetails.parse("{invdetails}\n{invheader}1|1|Trash|0|1||||||||||0\n{invdetails}\n{/invdetails}")
  c.eq(#open.items, 2)
  c.eq(#open.notes, 1)
end)
