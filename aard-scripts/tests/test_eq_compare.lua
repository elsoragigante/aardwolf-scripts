local T = require("testlib")
local compare = require("aard.eq_compare")

local function load(name) return compare.parse(T.fixture(name)) end

T.test("body: carried 4000199195 scores 35 vs worn 10", function(c)
  local r = load("compare_body_wearable.txt")
  c.eq(r.status, "ok")
  c.eq(r.listed, 8)
  c.eq(#r.candidates, 8)
  c.eq(r.worn, { id = 3941932836, level = 1, score = 10, name = "Neophyte's Glyph-woven Shirt" })
  c.eq(r.candidates[1], { id = 4000199195, level = 17, score = 35, name = "a constable badge" })
  c.truthy(r.candidates[1].score > r.worn.score, "is an upgrade")
end)

T.test("neck1: Neck2 row is wornInSlot", function(c)
  local r = load("compare_neck1.txt")
  c.eq(r.status, "ok")
  c.eq(r.listed, 12)
  c.eq(#r.candidates, 12)
  c.eq(r.worn.id, 3887177832)
  c.eq(r.worn.name, "Aylorian Academy training cloa", "cut at 30 chars")
  c.eq(r.candidates[1].id, 3999840769)
  c.eq(r.candidates[1].wornInSlot, "neck2")
  c.eq(r.candidates[1].score, 25)
  c.eq(r.candidates[2].wornInSlot, nil)
  c.eq(r.candidates[6].name, "====[a red dog collar]====")
end)

T.test("neck2: Neck1 row is wornInSlot", function(c)
  local r = load("compare_neck2.txt")
  c.eq(r.status, "ok")
  c.eq(#r.candidates, 12)
  c.eq(r.worn, { id = 3999840769, level = 24, score = 25, name = "(Polished) The Amulet of Rolac" })
  c.eq(r.candidates[1].wornInSlot, "neck1")
  c.eq(r.candidates[1].id, 3887177832)
end)

T.test("neck1 wearable: level 29 rows filtered by the game", function(c)
  local r = load("compare_neck1_wearable.txt")
  c.eq(r.listed, 10)
  c.eq(#r.candidates, 10)
  c.eq(r.candidates[1].wornInSlot, "neck2")
end)

T.test("waist: status none, worn item still read", function(c)
  local r = load("compare_waist_wearable.txt")
  c.eq(r.status, "none")
  c.eq(#r.candidates, 0)
  c.eq(r.worn.id, 3887153425)
  c.eq(r.worn.score, 50)
end)

T.test("second: status empty from a prompt-prefixed line", function(c)
  local r = load("compare_second_wearable.txt")
  c.eq(r.status, "empty")
  c.eq(r.worn, nil)
  c.eq(#r.candidates, 0)
  c.eq(r.emptySlotText, "dual wielded")
end)

T.test("wielded (no wearable keyword)", function(c)
  local r = load("compare_wielded.txt")
  c.eq(r.status, "ok")
  c.eq(r.worn.score, 150)
  c.eq(#r.candidates, 8)
  c.eq(r.candidates[1], { id = 4000257236, level = 24, score = 122, name = "an ethereal blade" })
end)

T.test("other slots parse with listed count == candidate count", function(c)
  for _, f in ipairs({ "compare_arms_wearable.txt", "compare_feet_wearable.txt",
                       "compare_head_wearable.txt", "compare_legs_wearable.txt",
                       "compare_torso_wearable.txt" }) do
    local r = load(f)
    c.eq(r.status, "ok", f)
    c.eq(#r.candidates, r.listed, f .. " count")
    c.truthy(r.worn, f .. " worn")
  end
  local torso = load("compare_torso_wearable.txt")
  c.eq(torso.candidates[6].name, "a ragged black suit >-|o")
end)

T.test("stray lines inside the block are ignored", function(c)
  local text = T.fixture("from-inveq/compare_body_wearable.txt")
  text = string.gsub(text, "(\n%s+19 a Minoan)",
    "\n[833/833hp 609/609mn 957/957mv 0qt 954tnl] > \nBob gossips: 'level 12 sword 1234567890 for 5'\nThe sun rises in the east.%1", 1)
  local r = compare.parse(text)
  c.eq(r.status, "ok")
  c.eq(#r.candidates, 8)
end)

T.test("no end marker -> incomplete", function(c)
  local r = compare.parse({
    "Wear Location   Lvl Item Description               Object Id    Score",
    "** This Item **   1 a Viper Skin Belt              3887153425      50",
  })
  c.eq(r.status, "incomplete")
  c.eq(r.worn.id, 3887153425)
end)

T.test("end-marker helpers", function(c)
  local k, n = compare.endMarker("[ 12 items listed ]")
  c.eq(k, "listed"); c.eq(n, 12)
  k, n = compare.endMarker("[ 1 item listed ]")
  c.eq(k, "listed"); c.eq(n, 1)
  c.eq(compare.endMarker("No matching items found."), "none")
  k, n = compare.endMarker("[833/833hp 609/609mn 957/957mv 0qt 954tnl] > You have nothing worn on your dual wielded.")
  c.eq(k, "empty"); c.eq(n, "dual wielded")
  c.eq(compare.endMarker("[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "), nil)
  c.eq(compare.isEnd("See 'compare <item> details' for detailed stats on a single item."), false)
  c.eq(compare.isStart("Comparing worn 'Squire's Vambraces' to worn/inventory items:"), true)
end)

T.test("paired slots: Rear, Rwrist, Rfinger rows are wornInSlot", function(c)
  local cases = {
    { "compare_lear_wearable.txt", 3984167947, "rear", 3984167939 },
    { "compare_lwrist_wearable.txt", 3887166066, "rwrist", 3941932651 },
    { "compare_lfinger_wearable.txt", 3984169146, "rfinger", 3984169145 },
  }
  for _, k in ipairs(cases) do
    local r = load(k[1])
    c.eq(r.status, "ok", k[1])
    c.eq(r.listed, 2, k[1])
    c.eq(r.worn.id, k[2], k[1])
    c.eq(r.candidates[1].wornInSlot, k[3], k[1])
    c.eq(r.candidates[1].id, k[4], k[1])
    c.eq(r.candidates[2].wornInSlot, nil, k[1])
  end
end)

T.test("medal1 with one medal worn: status none", function(c)
  local r = load("compare_medal1_wearable.txt")
  c.eq(r.status, "none")
  c.eq(r.worn.id, 3941219913)
  c.eq(r.worn.score, 120)
end)
