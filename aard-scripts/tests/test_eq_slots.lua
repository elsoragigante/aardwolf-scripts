local T = require("testlib")
local wearable = require("aard.eq_wearable")
local itemdata = require("aard.eq_itemdata")
local slots = require("aard.eq_slots")

local w = wearable.parse(T.fixture("from-inveq/wearable.txt"))
local eq = itemdata.parseEqdata(T.fixture("from-inveq/eqdata.txt"), w)

T.test("wearableFlagToSlots", function(c)
  c.eq(slots.wearableFlagToSlots("neck", w), { "neck1", "neck2" })
  c.eq(slots.wearableFlagToSlots("wield", w), { "wielded", "second" })
  c.eq(slots.wearableFlagToSlots("head", w), { "head" })
  c.eq(slots.wearableFlagToSlots("nosuch", w), {})
  local a = slots.wearableFlagToSlots("neck", w)
  a[1] = "changed"
  c.eq(w.byFlag.neck[1], "neck1", "returns a copy")
end)

T.test("emptySlots with default ignore (sleeping)", function(c)
  c.eq(slots.emptySlots(w, eq), { "medal2", "medal3", "medal4", "second", "above" })
  c.eq(slots.emptySlots(w, eq.items), { "medal2", "medal3", "medal4", "second", "above" }, "items array")
end)

T.test("emptySlots with custom ignore", function(c)
  c.eq(slots.emptySlots(w, eq, {}), { "medal2", "medal3", "medal4", "second", "above", "sleeping" })
  c.eq(slots.emptySlots(w, eq, { "sleeping", "medal2", "medal3", "medal4" }), { "second", "above" })
end)
