-- Ported from aard-invclean 0.5.0 (tests/test_report.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.report: model and console lines.
local T = require("testlib")
local report = require("aard.ic_report")
local itemdata = require("aard.itemdata")

-- A scan result made from fixtures 01 (invdata, keyring) and 02 (the bag).
local function scanResult()
  local p1 = itemdata.parse(T.fixture("01_batch_listing.txt"))
  local p2 = itemdata.parse(T.fixture("02_batch_details.txt"))
  local inv = itemdata.find(p1, "invdata").items
  local bag
  for _, it in ipairs(inv) do if it.type == 11 then bag = it end end
  return {
    status = "ok", errors = {},
    inventory = inv,
    keys = itemdata.find(p1, "keyring").items,
    containers = { { item = bag, status = "ok", items = itemdata.find(p2, "invdata", 3887193971).items } },
  }
end

local function entryText(e)
  return e.name .. " x" .. e.count .. " lvl" .. e.level .. (e.kept and " K" or "") .. " [" .. e.flags .. "]"
end

local function groupSummary(groups)
  local out = {}
  for _, g in ipairs(groups) do
    local entries = {}
    for _, e in ipairs(g.entries) do entries[#entries + 1] = entryText(e) end
    out[#out + 1] = { g.typeName, g.count, entries }
  end
  return out
end

T.test("formatTime", function(c)
  c.eq(report.formatTime(1194215), "13 d 19:43")
  c.eq(report.formatTime(655771), "7 d 14:09")
  c.eq(report.formatTime(59), "0 d 00:00")
  c.eq(report.formatTime(-1), "no timer")
  c.eq(report.formatTime(nil), "no timer")
end)

T.test("model from fixtures 01 + 02", function(c)
  local m = report.model(scanResult(), { keyWarnDays = 3 })
  c.eq(m.status, "ok")
  c.eq(groupSummary(m.groups), {
    { "Treasure", 2, { "Daily Blessing Campaign Reset Token x1 lvl1 K [N]",
      "Daily Blessing Reset Token x1 lvl1 K [N]" } },
    { "Potion", 6, { "(!(Griffon's Blood)!) x1 lvl1 [GH]", "Academy Black Lotus Potion x2 lvl1 [H]",
      "Academy Refresh Potion x1 lvl1 [H]", "Academy Healing Potion x2 lvl1 [H]" } },
    { "Container", 1, { "Vladia's Shopping Bag x1 lvl1 [GH]" } },
    { "Food", 2, { "Master of Riddles x2 lvl1 []" } },
    { "Boat", 1, { "Aylorian Academy canoe x1 lvl1 []" } },
  })
  local bag = m.groups[3].entries[1]
  c.eq(bag.contents.status, "ok")
  c.eq(bag.contents.count, 6)
  c.eq(groupSummary(bag.contents.groups), {
    { "Treasure", 1, { "an Aardwolf Newbie Guide - Unedited (type read newguide) x1 lvl1 []" } },
    { "Trash", 3, { "an entry pass x1 lvl1 []", "a fishing permit x1 lvl10 []",
      "a Pet Store Employee ID Card x1 lvl1 [G]" } },
    { "Portal", 2, { "x|| A MAGIC SCHOOL BUS ||x x1 lvl1 [NGH]", "Aylorian Academy portal x1 lvl1 [H]" } },
  })
  c.eq(m.groups[2].entries[2].ids, { 3887164454, 3887164453 })
  local keys = {}
  for i, k in ipairs(m.keys) do keys[i] = k.timeText .. " " .. k.name .. (k.warn and " !" or "") end
  c.eq(keys, { "7 d 14:09 a gate key", "7 d 14:21 an employee's keyring", "7 d 14:25 a room key",
    "7 d 14:38 a thin dragonscale key", "13 d 19:43 a small golden key", "13 d 19:43 a small golden key" })
  c.eq(m.totals, { carried = 12, kept = 2, unkept = 10, inContainers = 6, keys = 6 })
end)

T.test("key warning threshold is configurable", function(c)
  local m = report.model(scanResult(), { keyWarnDays = 8 })
  local warned = 0
  for _, k in ipairs(m.keys) do if k.warn then warned = warned + 1 end end
  c.eq(warned, 4)
  local lines = report.plain(report.build(m))
  local text = table.concat(lines, "\n")
  c.truthy(string.find(text, "  7 d 14:09   a gate key lvl 5  expires soon", 1, true), "warned key line")
  c.truthy(string.find(text, "  13 d 19:43  a small golden key\n", 1, true), "plain key line")
  local red = 0
  for _, line in ipairs(report.build(m)) do
    for _, s in ipairs(line) do if s.text == "  expires soon" and s.color == "red" then red = red + 1 end end
  end
  c.eq(red, 4)
end)

T.test("console lines", function(c)
  local lines = report.plain(report.build(report.model(scanResult(), {})))
  c.eq(lines, {
    "invclean: inventory report (read-only)",
    "Treasure (2)",
    "  Daily Blessing Campaign Reset Token (K) [N]",
    "  Daily Blessing Reset Token (K) [N]",
    "Potion (6)",
    "  (!(Griffon's Blood)!) [GH]",
    "  Academy Black Lotus Potion x2 [H]",
    "  Academy Refresh Potion [H]",
    "  Academy Healing Potion x2 [H]",
    "Container (1)",
    "  Vladia's Shopping Bag [GH]  6 items inside",
    "      Treasure (1)",
    "        an Aardwolf Newbie Guide - Unedited (type read newguide)",
    "      Trash (3)",
    "        an entry pass",
    "        a fishing permit lvl 10",
    "        a Pet Store Employee ID Card [G]",
    "      Portal (2)",
    "        x|| A MAGIC SCHOOL BUS ||x [NGH]",
    "        Aylorian Academy portal [H]",
    "Food (2)",
    "  Master of Riddles x2",
    "Boat (1)",
    "  Aylorian Academy canoe",
    "Keys (6)",
    "  7 d 14:09   a gate key lvl 5",
    "  7 d 14:21   an employee's keyring",
    "  7 d 14:25   a room key",
    "  7 d 14:38   a thin dragonscale key",
    "  13 d 19:43  a small golden key",
    "  13 d 19:43  a small golden key",
    "Totals: 12 carried, 2 kept, 10 unkept, 6 in containers, 6 keys",
  }, "lines")
end)

T.test("fixture 04: levels shown, merged only when the level matches", function(c)
  local inv = itemdata.find(itemdata.parse(T.fixture("04_post_hunt_listing.txt")), "invdata").items
  local m = report.model({ status = "ok", inventory = inv, containers = {}, errors = {} }, {})
  local armor = m.groups[2]
  c.eq(armor.typeName, "Armor")
  c.eq(armor.count, 15)
  local text = {}
  for _, e in ipairs(armor.entries) do text[#text + 1] = entryText(e) end
  c.eq(text, {
    "a businesslike skirt x2 lvl22 []", "a pair of high-heeled shoes x1 lvl23 []",
    "a smart blouse x3 lvl27 []", "a fashionable briefcase x2 lvl27 []", "a suit jacket x1 lvl33 []",
    "suit pants x1 lvl34 []", "dress shoes x1 lvl35 []", "a businesslike skirt x1 lvl19 []",
    "a pair of high-heeled shoes x1 lvl29 []", "a pair of high-heeled shoes x1 lvl28 []",
    "a fashionable briefcase x1 lvl30 []",
  })
  c.eq(m.totals, { carried = 28, kept = 2, unkept = 26, inContainers = 0, keys = 0 })
  c.eq(armor.entries[1].ids, { 4001833296, 4001915200 })
  local lines = report.plain(report.build(m))
  c.truthy(string.find(table.concat(lines, "\n"), "\n  a smart blouse x3 lvl 27\n", 1, true), "x3 lvl 27")
  c.truthy(string.find(table.concat(lines, "\n"), "Container (1)\n  Vladia's Shopping Bag [GH]  contents not read\n", 1, true), "unread bag")
end)

T.test("kept and unkept items with the same name are separate entries", function(c)
  local inv = {
    itemdata.parseLine("1,K,a pie,1,14,0,-1,-1"),
    itemdata.parseLine("2,,a pie,1,14,0,-1,-1"),
    itemdata.parseLine("3,K,a pie,1,14,0,-1,-1"),
  }
  local m = report.model({ status = "ok", inventory = inv }, {})
  c.eq(#m.groups[1].entries, 2)
  c.eq(m.groups[1].entries[1].count, 2)
  c.eq(m.totals.kept, 2)
end)

T.test("failed scan, errors, timeouts, empty", function(c)
  local m = report.model({ status = "failed", errors = { "invdata: timeout" } }, {})
  local lines = report.plain(report.build(m))
  c.eq(lines, {
    "invclean: inventory report (read-only)",
    "scan failed",
    "  no carried items read",
    "Keys (0)",
    "  none read",
    "error: invdata: timeout",
    "Totals: 0 carried, 0 kept, 0 unkept, 0 in containers, 0 keys",
  })
  local sr = scanResult()
  sr.containers[1].status = "timeout"
  sr.containers[1].items = {}
  sr.keys = { itemdata.parseLine("9,,a forever key,1,13,0,-1,-1") }
  local text = table.concat(report.plain(report.build(report.model(sr, {}))), "\n")
  c.truthy(string.find(text, "Vladia's Shopping Bag [GH]  contents not read (timeout)", 1, true), "timeout")
  c.truthy(string.find(text, "  no timer    a forever key", 1, true), "no timer")
  c.eq(report.model(nil).totals.carried, 0)
end)
