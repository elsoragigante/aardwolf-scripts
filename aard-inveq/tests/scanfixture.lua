-- A scan result built straight from the fixtures (what inveq.scan would
-- return after a full scan of the recorded character). Lua 5.1.
--   compare_<slot>_wearable.txt where it exists; compare_wielded.txt and
--   compare_neck2.txt (recorded without `wearable`); a synthesized "none"
--   block for every other occupied slot.
local T = require("testlib")
local wearable = require("inveq.wearable")
local itemdata = require("inveq.itemdata")
local compare = require("inveq.compare")
local mock = require("mock")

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

function M.build()
  local w = wearable.parse(T.fixture("wearable.txt"))
  local eq = itemdata.parseEqdata(T.fixture("eqdata.txt"), w)
  local inv = itemdata.parseInvdata(T.fixture("invdata.txt"), w)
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
