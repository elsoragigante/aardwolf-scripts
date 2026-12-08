local T = require("testlib")
local invdetails = require("aard.eq_invdetails")

local items = invdetails.parse(T.fixture("from-inveq/invdetails.txt"))
local byId = {}
for _, it in ipairs(items) do byId[it.id] = it end

T.test("five blocks", function(c)
  c.eq(#items, 5)
end)

T.test("breastplate 3941777200: score 70, torso, statmods", function(c)
  local it = byId[3941777200]
  c.eq(it.score, 70)
  c.eq(it.level, 1)
  c.eq(it.type, "Armor")
  c.eq(it.value, 500)
  c.eq(it.weight, 5)
  c.eq(it.wearloc, "torso")
  c.eq(it.flags, { "unique", "hum", "magic", "v3" })
  c.eq(it.owner, nil)
  c.eq(it.clan, nil)
  c.eq(it.timer, nil)
  c.eq(#it.statmods, 6)
  c.eq(it.statmods[1], { name = "Hit roll", value = 1 })
  c.eq(it.stats.Constitution, 2)
end)

T.test("blade 4000257236: score 122, weapon line", function(c)
  local it = byId[4000257236]
  c.eq(it.score, 122)
  c.eq(it.wearloc, "wield")
  c.eq(it.flagSet["anti-good"], true)
  c.eq(it.weapon.weapontype, "sword")
  c.eq(it.weapon.avgdamage, 28)
  c.eq(it.weapon.damtype, "slash")
  c.eq(it.weapon.raw, { "sword", "28", "slash", "Slash", "" })
end)

T.test("headpiece, amulet, bag", function(c)
  c.eq(byId[4000257235].score, 0)
  c.eq(byId[4000257235].wearloc, "head")
  c.eq(byId[4000257235].stats.Mana, 20)
  c.eq(byId[3999832649].wearloc, "neck")
  c.eq(byId[3999832649].level, 26)
  local bag = byId[3887193971]
  c.eq(bag.wearloc, nil, "blank wearloc")
  c.eq(bag.type, "Container")
  c.eq(bag.containers, { "300|20|9|5|8|6|80" })
  c.eq(bag.flags, { "glow", "hum", "magic", "burn-proof", "v3" })
end)
