-- Ported from aard-invclean 0.5.0 (tests/test_classify.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.classify: classification table built from the fixtures (rows
-- from 04 and 07, details from 02, 05 and 08), and needsDetails.
local T = require("testlib")
local classify = require("aard.ic_classify")
local rules = require("aard.ic_rules")
local itemdata = require("aard.itemdata")
local invdetails = require("aard.ic_invdetails")
local F = require("ic_fixturedata")

local ID = F.ID
local function row04(id) return F.row(F.inv04, id) end
local function det(id) return assert(F.details[id], "no details for " .. id) end

local function rulesWith(t)
  local r = rules.defaults()
  for k, v in pairs(t or {}) do r[k] = v end
  return r
end

local function check(c, item, details, r, category, reason, label)
  local v = classify.classify(item, details, r)
  c.eq(v.category, category, label .. " category")
  if reason then c.eq(v.reason, reason, label .. " reason") end
end

T.test("defaults: loot from fixture 04 with details from fixture 05", function(c)
  local r = rules.defaults()
  check(c, row04(ID.ball), det(ID.ball), r, "REVIEW", "Trash", "ball")
  for _, name in ipairs({ "skirt", "briefcase", "jacket", "dressShoes", "blouse" }) do
    check(c, row04(ID[name]), det(ID[name]), r, "GEAR", "type Armor", name)
  end
end)

T.test("sellTypes {10}: the ball is SELL; gearPolicy sell: armor is SELL", function(c)
  check(c, row04(ID.ball), det(ID.ball), rulesWith{ sellTypes = { 10 } }, "SELL", "sellTypes Trash", "ball")
  local r = rulesWith{ gearPolicy = "sell" }
  for _, name in ipairs({ "skirt", "briefcase", "jacket", "dressShoes", "blouse" }) do
    check(c, row04(ID[name]), det(ID[name]), r, "SELL", "gearPolicy sell", name)
  end
  check(c, row04(ID.ball), det(ID.ball), r, "REVIEW", "Trash", "ball unaffected by gearPolicy")
end)

T.test("the nosell training boots (07 row, 08 details) are MARKED (nosell, auto), not GEAR", function(c)
  local boots = F.row(F.inv07, ID.boots)
  c.eq(boots.type, 7)
  check(c, boots, det(ID.boots), rules.defaults(), "MARKED", "nosell", "boots")
  check(c, boots, det(ID.boots), rulesWith{ gearPolicy = "sell" }, "MARKED", "nosell", "boots, gearPolicy sell")
  check(c, boots, det(ID.boots), rulesWith{ sellNames = { "boots" } }, "MARKED", "nosell", "nosell beats sellNames: it can never be sold")
end)

T.test("tokens: K is KEPT; without K the unique token is PROTECTED although owned", function(c)
  local r = rules.defaults()
  check(c, row04(ID.campaignToken), det(ID.campaignToken), r, "KEPT", "kept", "token")
  check(c, row04(ID.resetToken), nil, r, "KEPT", "kept", "reset token")
  local unkept = F.with(row04(ID.campaignToken), { flags = { N = true }, flagString = "N" })
  c.eq(det(ID.campaignToken).owner, "Redmond")
  check(c, unkept, det(ID.campaignToken), r, "PROTECTED", "unique", "unkept token")
  check(c, unkept, det(ID.campaignToken), rulesWith{ sellNames = { "token" }, sellTypes = { 6 } },
    "PROTECTED", "unique", "sell rules never beat unique")
end)

T.test("HAZARD: unkept nosell Academy potions, food and Griffon's Blood are CONSUMABLE", function(c)
  local r = rules.defaults()
  for _, name in ipairs({ "healing", "healing2", "lotus", "lotus2", "refresh", "griffon", "food", "food2" }) do
    local item = row04(ID[name])
    c.eq(item.flags.K, nil, name .. " is unkept in 04")
    local d = F.details[ID[name]]
    check(c, item, d, r, "CONSUMABLE", nil, name)
  end
  c.eq(det(ID.healing2).flagSet.nosell, true, "the healing potion is nosell")
  check(c, row04(ID.healing2), det(ID.healing2), r, "CONSUMABLE", "type Potion", "nosell potion")
  -- Even with every type planned for sale, a consumable is never SELL/DISPOSE.
  check(c, row04(ID.healing2), det(ID.healing2), rulesWith{ sellTypes = { 8, 14 }, gearPolicy = "sell" },
    "CONSUMABLE", "type Potion", "potion with sellTypes 8")
  check(c, row04(ID.food), det(ID.food), rulesWith{ sellTypes = { 14 } }, "CONSUMABLE", "type Food", "food")
end)

T.test("canoe (15) and bag (11) are PROTECTED; a keyring key too", function(c)
  local r = rulesWith{ sellTypes = { 10, 11, 15 }, gearPolicy = "sell" }
  check(c, row04(ID.canoe), nil, r, "PROTECTED", "type Boat", "canoe")
  check(c, row04(ID.bag), det(ID.bag), r, "PROTECTED", "type Container", "bag")
  check(c, F.row(F.keys01, ID.key), det(ID.key), r, "PROTECTED", "type Key", "key")
end)

T.test("made-up items: owned armor is OWNED; armor without details is UNKNOWN", function(c)
  local r = rules.defaults()
  local helm = itemdata.parseLine("4100000001,,a gilded helm,20,7,0,-1,-1")
  local d = invdetails.parseBlock({ "{invheader}4100000001|20|Armor|40|5|head|magic, v3|Someone|||||||12" })
  check(c, helm, d, r, "OWNED", "owner Someone", "owned helm")
  check(c, helm, d, rulesWith{ sellNames = { "helm" } }, "OWNED", nil, "owned beats sellNames")
  check(c, helm, nil, r, "UNKNOWN", "no details", "helm without details")
  check(c, helm, nil, rulesWith{ sellNames = { "helm" } }, "UNKNOWN", "no details",
    "no sale planned without details")
  check(c, row04(ID.pants), nil, r, "UNKNOWN", "no details", "suit pants (no capture)")
end)

T.test("held, value 0, name rules, patterns, review types", function(c)
  local r = rules.defaults()
  local trinket = itemdata.parseLine("4100000002,,a held trinket,5,6,0,-1,-1")
  local held = invdetails.parseBlock({ "{invheader}4100000002|5|Treasure|10|1|hold|held, v3|||||||0" })
  check(c, trinket, held, r, "PROTECTED", "held", "held")
  local zero = invdetails.parseBlock({ "{invheader}4100000002|5|Treasure|0|1||v3|||||||0" })
  check(c, trinket, zero, r, "MARKED", "value 0", "value 0")
  local ten = invdetails.parseBlock({ "{invheader}4100000002|5|Treasure|10|1||v3|||||||0" })
  check(c, trinket, ten, r, "REVIEW", "Treasure", "treasure")
  check(c, trinket, ten, rulesWith{ disposeNames = { "TRINKET" } }, "MARKED", "rule", "dispose name")
  check(c, trinket, ten, rulesWith{ sellNames = { "pat:^a %a+ trinket$" } }, "SELL",
    "sellNames 'pat:^a %a+ trinket$'", "sell pattern")
  check(c, trinket, ten, rulesWith{ protectNames = { "pat:trinket$" }, sellNames = { "trinket" } },
    "PROTECTED", "protectNames 'pat:trinket$'", "protect beats sell")
  -- Consumables come before every mark (0.4.0).
  check(c, row04(ID.griffon), nil, rulesWith{ disposeNames = { "griffon" } }, "CONSUMABLE",
    "type Potion", "a disposeNames rule never marks a consumable")
  -- A type in no list is REVIEW.
  local light = itemdata.parseLine("4100000003,,a strange device,5,23,0,-1,-1")
  check(c, light, nil, rulesWith{ protectedTypes = { 11 } }, "UNKNOWN", "no details", "type 23 unprotected, no details")
  check(c, light, ten, rulesWith{ protectedTypes = { 11 } }, "REVIEW", "Unused", "type 23 unprotected")
  -- The bag's contents: the template protect names cover them.
  for _, item in ipairs(F.bag02) do
    local v = classify.classify(item, nil, r)
    c.eq(v.category, "PROTECTED", item.name)
  end
end)

T.test("needsDetails: exactly the 16 loot items of fixture 04", function(c)
  local r = rules.defaults()
  local ids = {}
  for _, item in ipairs(F.inv04) do
    if classify.needsDetails(item, r) then ids[#ids + 1] = item.id end
  end
  table.sort(ids)
  local want = {}
  for i, id in ipairs(F.LOOT) do want[i] = id end
  table.sort(want)
  c.eq(ids, want)
  c.eq(#ids, 16)
  -- Kept, protected-name and protected-type items are never queried.
  c.eq(classify.needsDetails(F.row(F.inv07, ID.bag), r), false, "kept bag")
  local permit = F.row(F.bag02, 3984232537)
  c.eq(classify.needsDetails(permit, r), false, "protected name")
  c.eq(classify.needsDetails(permit, rulesWith{ protectNames = {} }), true, "unprotected trash")
end)

-- 0.4.0: marks.lua entries (manual dispose marks, shop refusals).
T.test("marks: manual mark -> MARKED, refusal -> REFUSED, MARKED wins, protections win", function(c)
  local r = rules.defaults()
  local skirt, sd = row04(ID.skirt), det(ID.skirt)
  local key = string.format("%.0f", ID.skirt)
  local function with(entry) return { marks = { [key] = entry } } end
  local user = { kind = "dispose", reason = "user", name = skirt.name, level = skirt.level, type = skirt.type }
  local refused = { kind = "refused", reason = "refused by Xena", keeper = "Xena", time = 5,
    name = skirt.name, level = skirt.level, type = skirt.type }
  local v = classify.classify(skirt, sd, r, with(user))
  c.eq({ v.category, v.reason, v.manual }, { "MARKED", "user", true })
  v = classify.classify(skirt, sd, r, with(refused))
  c.eq({ v.category, v.keeper, v.time }, { "REFUSED", "Xena", 5 })
  local fromRefused = { kind = "dispose", reason = "refused by Xena", keeper = "Xena" }
  c.eq(classify.classify(skirt, sd, r, with(fromRefused)).category, "MARKED", "MARKED wins over REFUSED")
  -- sellNames still yields SELL over a remembered refusal.
  c.eq(classify.classify(skirt, sd, rulesWith{ sellNames = { "skirt" } }, with(refused)).category, "SELL")
  -- An automatic reason stored in the file is ignored (re-derived from details).
  c.eq(classify.classify(skirt, sd, r, with({ kind = "dispose", reason = "nosell" })).category, "GEAR")
  -- Marks never override KEPT, PROTECTED, OWNED, UNKNOWN or CONSUMABLE.
  local function idKey(item) return string.format("%.0f", item.id) end
  local function marked(item, d, label, want)
    local ctx = { marks = { [idKey(item)] = { kind = "dispose", reason = "user" } } }
    c.eq(classify.classify(item, d, r, ctx).category, want, label)
  end
  marked(F.row(F.inv07, ID.griffon), det(ID.griffon), "kept", "KEPT")
  marked(row04(ID.bag), det(ID.bag), "bag", "PROTECTED")
  marked(F.with(row04(ID.campaignToken), { flags = {}, unique = 0 }), det(ID.campaignToken), "held token", "PROTECTED")
  local helmD = require("aard.ic_invdetails").parseBlock({ "{invheader}4001829148|33|Armor|33|40|head|magic|Someone|||||||1" })
  marked(row04(ID.jacket), helmD, "owned", "OWNED")
  marked(row04(ID.healing2), det(ID.healing2), "nosell potion", "CONSUMABLE")
  marked(skirt, nil, "no details", "UNKNOWN")
end)
