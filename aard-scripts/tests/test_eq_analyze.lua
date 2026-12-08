local T = require("testlib")
local analyze = require("aard.eq_analyze")
local wearable = require("aard.eq_wearable")
local scanfixture = require("eqscanfixture")

local function ids(list)
  local out = {}
  for i, x in ipairs(list) do out[i] = x.id or x.item.id end
  return out
end

-- Fixture-based ------------------------------------------------------------

T.test("fixtures: the body upgrade is the only one", function(c)
  local a = analyze.analyze(scanfixture.build(), {})
  c.eq(#a.upgrades, 1)
  local u = a.upgrades[1]
  c.eq(u.slot, "body")
  c.eq(u.item.id, 4000199195)
  c.eq(u.item.score, 35)
  c.eq(u.worn.id, 3941932836)
  c.eq(u.worn.score, 10)
  c.eq(u.gain, 25)
  c.eq(u.paired, false)
end)

T.test("fixtures: no upgrades in head, torso, arms, legs, feet, waist, neck1, neck2", function(c)
  local a = analyze.analyze(scanfixture.build(), {})
  local bySlot = {}
  for _, u in ipairs(a.upgrades) do bySlot[u.slot] = true end
  for _, slot in ipairs({ "head", "torso", "arms", "legs", "feet", "waist", "neck1", "neck2" }) do
    c.eq(bySlot[slot], nil, slot)
  end
end)

T.test("fixtures (no shield, nothing held): empty second takes the top 3 from compare wielded", function(c)
  local a = analyze.analyze(scanfixture.build{ offhandFree = true }, {})
  local second
  for _, e in ipairs(a.empties) do
    if e.flag == "wield" then second = e end
  end
  c.truthy(second, "wield entry")
  c.eq(second.slots, { "second" })
  c.eq(second.from, "wielded")
  c.eq(second.status, "ok")
  c.eq(ids(second.candidates), { 4000257236, 3997755035, 3998886115 })
  c.eq(second.candidates[1].score, 122)
  c.eq(second.candidates[2].score, 112)
  c.eq(second.candidates[3].score, 104)
end)

T.test("fixtures: medal2-4 grouped, nothing fits (medal1 compare: none)", function(c)
  local a = analyze.analyze(scanfixture.build(), {})
  local medal
  for _, e in ipairs(a.empties) do
    if e.flag == "medal" then medal = e end
  end
  c.truthy(medal, "medal entry")
  c.eq(medal.slots, { "medal2", "medal3", "medal4" })
  c.eq(medal.from, "medal1")
  c.eq(medal.status, "none")
  c.eq(medal.candidates, {})
end)

T.test("fixtures: above is unchecked, sleeping ignored", function(c)
  local a = analyze.analyze(scanfixture.build(), {})
  c.eq(#a.unchecked, 1)
  c.eq(a.unchecked[1].flag, "above")
  c.eq(a.unchecked[1].slots, { "above" })
  c.eq(analyze.uncheckedSlots(a), { "above" })
  c.eq(#a.empties, 1, "medal; second is skipped (the fixture wears a shield)")
end)

T.test("fixtures: ignoreSlots {} reports sleeping as unchecked too", function(c)
  local a = analyze.analyze(scanfixture.build(), { ignoreSlots = {} })
  c.eq(analyze.uncheckedSlots(a), { "above", "sleeping" })
end)

T.test("fixtures: minDiff 30 removes the +25 body upgrade", function(c)
  local a = analyze.analyze(scanfixture.build(), { minDiff = 30 })
  c.eq(#a.upgrades, 0)
end)

T.test("a timed-out sibling compare leaves the empty slot unchecked", function(c)
  local scan = scanfixture.build{ offhandFree = true }
  scan.compares.wielded = { status = "timeout", candidates = {} }
  local a = analyze.analyze(scan, {})
  c.eq(analyze.uncheckedSlots(a), { "shield", "second", "hold", "above" })
  c.eq(a.unchecked[2].reason, "compare wielded failed")
end)

-- Synthetic ----------------------------------------------------------------

local WEARABLE = wearable.parse({
  "  5        neck1  [ Worn around neck    ]:             neck",
  "  6        neck2  [ Worn around neck    ]:             neck",
  "  8       medal1  [ Pinned to chest1    ]:            medal",
  "  9       medal2  [ Pinned to chest2    ]:            medal",
  " 10       medal3  [ Pinned to chest3    ]:            medal",
  " 11       medal4  [ Pinned to chest4    ]:            medal",
  " 13         body  [ Worn around body    ]:             body",
})

local function cand(id, score, wornIn)
  return { id = id, score = score, level = 1, name = "item " .. id, wornInSlot = wornIn }
end

-- worn: slot -> { id, score }; tables: slot -> compare result.
local function synth(worn, tables)
  local items, slots = {}, {}
  for _, slot in ipairs(WEARABLE.order) do
    if worn[slot] then
      items[#items + 1] = { id = worn[slot].id, slot = slot, wearloc = WEARABLE.slots[slot].num }
      slots[#slots + 1] = slot
    end
  end
  return { wearable = WEARABLE, eqdata = { items = items }, slots = slots, compares = tables }
end

local function ok(wornId, wornScore, cands)
  return { status = "ok", worn = { id = wornId, score = wornScore, name = "worn " .. wornId },
    candidates = cands }
end

T.test("paired slots: reported once, against the lower worn score", function(c)
  local scan = synth({ neck1 = { id = 1, score = 20 }, neck2 = { id = 2, score = 25 } }, {
    neck1 = ok(1, 20, { cand(2, 25, "neck2"), cand(100, 22) }),
    neck2 = ok(2, 25, { cand(100, 22), cand(1, 20, "neck1") }),
  })
  local a = analyze.analyze(scan, {})
  c.eq(#a.upgrades, 1)
  c.eq(a.upgrades[1].slot, "neck1")
  c.eq(a.upgrades[1].gain, 2)
  c.eq(a.upgrades[1].worn.id, 1)
  c.eq(a.upgrades[1].paired, true)
  -- Swapped: now neck2 holds the lower score.
  scan = synth({ neck1 = { id = 1, score = 25 }, neck2 = { id = 2, score = 20 } }, {
    neck1 = ok(1, 25, { cand(100, 22) }),
    neck2 = ok(2, 20, { cand(100, 22) }),
  })
  a = analyze.analyze(scan, {})
  c.eq(#a.upgrades, 1)
  c.eq(a.upgrades[1].slot, "neck2")
  c.eq(a.upgrades[1].gain, 2)
end)

T.test("paired slots: equal worn scores go to the first slot", function(c)
  local scan = synth({ neck1 = { id = 1, score = 20 }, neck2 = { id = 2, score = 20 } }, {
    neck1 = ok(1, 20, { cand(100, 30) }),
    neck2 = ok(2, 20, { cand(100, 30) }),
  })
  local a = analyze.analyze(scan, {})
  c.eq(#a.upgrades, 1)
  c.eq(a.upgrades[1].slot, "neck1")
end)

T.test("minDiff: default 1, equal scores are not upgrades", function(c)
  local scan = synth({ body = { id = 1, score = 10 } }, {
    body = ok(1, 10, { cand(100, 10), cand(101, 11), cand(102, 14) }),
  })
  c.eq(ids(analyze.analyze(scan, {}).upgrades), { 102, 101 })
  c.eq(ids(analyze.analyze(scan, { minDiff = 4 }).upgrades), { 102 })
  c.eq(ids(analyze.analyze(scan, { minDiff = 0 }).upgrades), { 102, 101, 100 })
end)

T.test("maxPerSlot keeps the best gains", function(c)
  local scan = synth({ body = { id = 1, score = 10 } }, {
    body = ok(1, 10, { cand(100, 12), cand(101, 50), cand(102, 30), cand(103, 40), cand(104, 11) }),
  })
  c.eq(ids(analyze.analyze(scan, {}).upgrades), { 101, 103, 102 })
  c.eq(ids(analyze.analyze(scan, { maxPerSlot = 1 }).upgrades), { 101 })
  c.eq(#analyze.analyze(scan, { maxPerSlot = 10 }).upgrades, 5)
end)

T.test("empty medal2-4 grouped into one entry with medal1's candidates", function(c)
  local scan = synth({ medal1 = { id = 1, score = 120 } }, {
    medal1 = ok(1, 120, { cand(100, 5), cand(101, 50), cand(102, 9), cand(103, 1) }),
  })
  local a = analyze.analyze(scan, {})
  c.eq(#a.empties, 1)
  local e = a.empties[1]
  c.eq(e.slots, { "medal2", "medal3", "medal4" })
  c.eq(e.from, "medal1")
  c.eq(ids(e.candidates), { 101, 102, 100 })
  c.eq(ids(analyze.analyze(scan, { maxEmpty = 1 }).empties[1].candidates), { 101 })
  -- neck and body have nothing worn: unchecked, grouped by flag.
  c.eq(#a.unchecked, 2)
  c.eq(a.unchecked[1].flag, "neck")
  c.eq(a.unchecked[1].slots, { "neck1", "neck2" })
  c.eq(a.unchecked[2].slots, { "body" })
end)

T.test("empty paired slot skips the item worn in the sibling", function(c)
  local scan = synth({ neck1 = { id = 1, score = 20 } }, {
    neck1 = ok(1, 20, { cand(100, 5), cand(101, 7) }),
  })
  scan.compares.neck1.candidates[3] = cand(2, 99, "neck2") -- not possible here, but must be skipped
  local a = analyze.analyze(scan, {})
  c.eq(a.empties[1].slots, { "neck2" })
  c.eq(ids(a.empties[1].candidates), { 101, 100 })
end)

T.test("no wearable table: empty result", function(c)
  c.eq(analyze.analyze({}, {}), { upgrades = {}, empties = {}, unchecked = {}, skipped = {} })
end)

T.test("exact duplicates collapse into one entry before the per-slot cut", function(c)
  local scan = scanfixture.build()
  local body = scan.compares.body
  -- three identical shields and one different item, all beating the worn score
  local extra = {
    { id = 900001, level = 24, name = "a make-shift shield", score = 40 },
    { id = 900002, level = 24, name = "a make-shift shield", score = 40 },
    { id = 900003, level = 24, name = "a make-shift shield", score = 40 },
    { id = 900004, level = 24, name = "a make-shift shield", score = 39 },
    { id = 900005, level = 23, name = "a make-shift shield", score = 40 },
  }
  for _, x in ipairs(extra) do body.candidates[#body.candidates + 1] = x end
  local a = analyze.analyze(scan, { maxPerSlot = 3 })
  local bodyUps = {}
  for _, u in ipairs(a.upgrades) do
    if u.slot == "body" then bodyUps[#bodyUps + 1] = u end
  end
  c.eq(#bodyUps, 3)
  c.eq(bodyUps[1].item.ids, { 900001, 900002, 900003 })
  c.eq(bodyUps[1].item.count, 3)
  c.eq(bodyUps[1].item.id, 900001)
  c.eq(bodyUps[2].item.ids, { 900005 }, "other level: separate")
  c.eq(bodyUps[3].item.ids, { 900004 }, "other score: separate")
end)

T.test("collapse uses full names from invdata: different full names stay apart", function(c)
  local names = { [1] = "a very long item name that is cut off A", [2] = "a very long item name that is cut off B" }
  local list = {
    { id = 1, name = "a very long item name that is", level = 5, score = 3 },
    { id = 2, name = "a very long item name that is", level = 5, score = 3 },
    { id = 3, name = "x", level = 5, score = 3 },
    { id = 4, name = "x", level = 5, score = 3 },
  }
  local out = analyze.collapse(list, names)
  c.eq(#out, 3)
  c.eq(out[3].ids, { 3, 4 })
end)
