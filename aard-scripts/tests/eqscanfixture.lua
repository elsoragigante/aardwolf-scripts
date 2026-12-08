-- A scan result built straight from the fixtures (what inveq.scan would
-- return after a full scan of the recorded character). Lua 5.1.
--   compare_<slot>_wearable.txt where it exists; compare_wielded.txt and
--   compare_neck2.txt (recorded without `wearable`); a synthesized "none"
--   block for every other occupied slot.
local T = require("testlib")
local wearable = require("aard.eq_wearable")
local itemdata = require("aard.eq_itemdata")
local compare = require("aard.eq_compare")
local mock = require("eqmock")

local M = {}

M.REAL = {
  head = "compare_head_wearable.txt", torso = "compare_torso_wearable.txt",
  body = "compare_body_wearable.txt", waist = "compare_waist_wearable.txt",
  arms = "compare_arms_wearable.txt", legs = "compare_legs_wearable.txt",
  feet = "compare_feet_wearable.txt", neck1 = "compare_neck1_wearable.txt",
  neck2 = "compare_neck2.txt", lear = "compare_lear_wearable.txt",
  lwrist = "compare_lwrist_wearable.txt", lfinger = "compare_lfinger_wearable.txt",
  medal1 = "compare_medal1_wearable.txt", wielded = "compare_wielded.txt",
}

-- The recorded character wears a shield (slot `shield`, wear location 23)
-- and holds a potion (slot `hold`, 26), so its empty `second` slot is
-- skipped (dual wield would remove both). M.eqdataText{ drop = { "shield",
-- "hold" } } is the same eqdata without those rows.
function M.eqdataText(opts)
  opts = opts or {}
  local text = T.fixture("from-inveq/eqdata.txt")
  if not opts.drop then return text end
  local w = wearable.parse(T.fixture("from-inveq/wearable.txt"))
  local dropNum = {}
  for _, slot in ipairs(opts.drop) do dropNum[tostring(w.slots[slot].num)] = true end
  local out = {}
  for line in string.gmatch(text, "[^\n]+") do
    local loc = string.match(line, ",(%-?%d+),%-?%d+%s*$")
    if not (loc and dropNum[loc] and string.find(line, "^%d")) then out[#out + 1] = line end
  end
  return table.concat(out, "\n") .. "\n"
end

-- opts.offhandFree: no shield worn and nothing held (second is suggested).
function M.build(opts)
  opts = opts or {}
  local w = wearable.parse(T.fixture("from-inveq/wearable.txt"))
  local eq = itemdata.parseEqdata(M.eqdataText(opts.offhandFree and { drop = { "shield", "hold" } } or nil), w)
  local inv = itemdata.parseInvdata(T.fixture("from-inveq/invdata.txt"), w)
  local result = { status = "ok", wearable = w, eqdata = eq, invdata = inv,
    slots = {}, compares = {}, errors = {} }
  for _, slot in ipairs(w.order) do
    if eq.bySlot[slot] and slot ~= "sleeping" then
      result.slots[#result.slots + 1] = slot
      local file = M.REAL[slot]
      local text = file and T.fixture(file) or mock.noneBlock(eq.bySlot[slot])
      result.compares[slot] = compare.parse(text)
    end
  end
  return result
end

return M
