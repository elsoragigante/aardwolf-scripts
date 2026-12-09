-- Ported from aard-invclean 0.5.0 (tests/test_messages.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.messages and invclean.showskill.
local T = require("testlib")
local messages = require("aard.ic_messages")
local showskill = require("aard.ic_showskill")
local util = require("aard.ic_util")

local PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

T.test("keep messages", function(c)
  c.eq(messages.keepAdded("Keep status added to Vladia's Shopping Bag."),
    { kind = "keep", count = 1, name = "Vladia's Shopping Bag" })
  c.eq(messages.keepAdded(PROMPT .. "Keep status added to 2 * Master of Riddles."),
    { kind = "keep", count = 2, name = "Master of Riddles" })
  c.eq(messages.keepAdded("Keep status added to (!(Griffon's Blood)!)."),
    { kind = "keep", count = 1, name = "(!(Griffon's Blood)!)" })
  c.eq(messages.keepAdded("**NOTE: This is NOT the same as a 'keepflag'"), nil)
end)

T.test("every keep line in fixture 06", function(c)
  local found = {}
  for _, line in ipairs(util.toLines(T.fixture("06_keep_sell_session.txt"))) do
    local m = messages.keepAdded(line)
    if m then found[#found + 1] = m.count .. " " .. m.name end
  end
  c.eq(found, { "1 Vladia's Shopping Bag", "1 (!(Griffon's Blood)!)", "2 Master of Riddles",
    "1 Aylorian Academy canoe", "2 Academy Black Lotus Potion", "1 Academy Refresh Potion",
    "2 Academy Healing Potion" })
end)

T.test("sell messages from fixture 06", function(c)
  local sold = {}
  for _, line in ipairs(util.toLines(T.fixture("06_keep_sell_session.txt"))) do
    local m = messages.sold(line)
    if m then sold[#sold + 1] = m end
  end
  c.eq(#sold, 8)
  c.eq(sold[1], { kind = "sold", count = 1, name = "a bright red ball",
    keeper = "Master Weaponsmith Xena", gold = 1 })
  c.eq(sold[2], { kind = "sold", count = 3, name = "a businesslike skirt",
    keeper = "Master Weaponsmith Xena", gold = 28 })
  c.eq(sold[7].name, "suit pants")
  local total = 0
  for _, m in ipairs(sold) do total = total + m.gold end
  c.eq(total, 167)
  c.eq(messages.sold("You sell a key to the city to Bob for 1,200 gold.").name, "a key to the city")
  c.eq(messages.sold("You sell a key to the city to Bob for 1,200 gold.").gold, 1200)
end)

T.test("value quote, not interested, drop, not impressed", function(c)
  c.eq(messages.valueQuote("Master Weaponsmith Xena tells you 'I would pay around 1 gold coin for a bright red ball.'"),
    { kind = "value", keeper = "Master Weaponsmith Xena", gold = 1, name = "a bright red ball" })
  c.eq(messages.valueQuote("Master Weaponsmith Xena tells you 'I would pay around 11 gold coins for a businesslike skirt.'").gold, 11)
  c.eq(messages.valueQuote("Bob tells you 'hello.'"), nil)
  c.eq(messages.notInterested(PROMPT .. "Master Weaponsmith Xena is not interested in Aylorian Academy training boots."),
    { kind = "notInterested", keeper = "Master Weaponsmith Xena", name = "Aylorian Academy training boots" })
  c.eq(messages.dropped("You drop Aylorian Academy training boots."),
    { kind = "drop", count = 1, name = "Aylorian Academy training boots" })
  c.eq(messages.notImpressed(PROMPT .. "The Foundation is not impressed with Aylorian Academy training boots."),
    { kind = "notImpressed", god = "The Foundation", name = "Aylorian Academy training boots" })
  c.eq(messages.notImpressed("Some Other God is not impressed with a rock.").god, "Some Other God")
end)

T.test("parse dispatches; unrelated lines give nil; bad input", function(c)
  local kinds = {}
  for _, f in ipairs({ "06_keep_sell_session.txt", "07_unkept_and_boots_refusal.txt", "08_boots_disposal.txt" }) do
    for _, line in ipairs(util.toLines(T.fixture(f))) do
      local m = messages.parse(line)
      if m then kinds[m.kind] = (kinds[m.kind] or 0) + 1 end
    end
  end
  c.eq(kinds, { keep = 7, value = 2, sold = 8, notInterested = 1, drop = 1, notImpressed = 1 })
  c.eq(messages.parse("You say 'hi'"), nil)
  c.eq(messages.parse(nil), nil)
  c.eq(messages.parse(42), nil)
  c.eq(messages.notInterested(" is not interested in x."), nil)
end)

T.test("showskill headers from fixture 03", function(c)
  c.eq(showskill.parse(T.fixture("03_showskill.txt")),
    { { sn = 24, name = "Cure critical" }, { sn = 48, name = "Fly" } })
  c.eq(showskill.parseHeader("      Levels for Cure critical (Sn: 24)   (Nofail Spell)"),
    { sn = 24, name = "Cure critical" })
  c.eq(showskill.parseHeader("Mage                Level :  36"), nil)
  c.eq(showskill.parseHeader(nil), nil)
end)
