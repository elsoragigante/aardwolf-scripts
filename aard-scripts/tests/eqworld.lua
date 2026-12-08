-- Game responses for eqcheck tests, from aard-inveq's fixtures (copied to
-- fixtures/from-inveq/). Lua 5.1.
--
--   EW.PROMPT                        aard-inveq's recorded prompt
--   EW.responses(opts)               command -> reply text for the whole eqcheck:
--       invdata, eqdata (fixtures), keyring data (synthetic: empty), invdata
--       <bag> (synthetic: the bag 3887193971 is empty), wearable, compare
--       <slot> wearable (the real captures where they exist, else a synthetic
--       "none" block, as aard-inveq's tests did)
--       opts.offhandFree: eqdata without the shield and held rows
--   EW.noneBlock(item)               a compare block with no candidates
--   EW.eqdataText(opts)              eqdata.txt, optionally without some slots
--   EW.REAL                          slot -> real compare capture
local T = require("testlib")
local wearable = require("aard.eq_wearable")
local itemdata = require("aard.eq_itemdata")

local M = {}

M.PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "
M.BAG = 3887193971

M.REAL = {
  head = "compare_head_wearable.txt", torso = "compare_torso_wearable.txt",
  body = "compare_body_wearable.txt", waist = "compare_waist_wearable.txt",
  arms = "compare_arms_wearable.txt", legs = "compare_legs_wearable.txt",
  feet = "compare_feet_wearable.txt", neck1 = "compare_neck1_wearable.txt",
  neck2 = "compare_neck2.txt", lear = "compare_lear_wearable.txt",
  lwrist = "compare_lwrist_wearable.txt", lfinger = "compare_lfinger_wearable.txt",
  medal1 = "compare_medal1_wearable.txt", wielded = "compare_wielded.txt",
}

function M.fixture(name) return T.fixture("from-inveq/" .. name) end

function M.eqdataText(opts)
  opts = opts or {}
  local text = M.fixture("eqdata.txt")
  if not opts.drop then return text end
  local w = wearable.parse(M.fixture("wearable.txt"))
  local dropNum = {}
  for _, slot in ipairs(opts.drop) do dropNum[tostring(w.slots[slot].num)] = true end
  local out = {}
  for line in string.gmatch(text, "[^\n]+") do
    local loc = string.match(line, ",(%-?%d+),%-?%d+%s*$")
    if not (loc and dropNum[loc] and string.find(line, "^%d")) then out[#out + 1] = line end
  end
  return table.concat(out, "\n") .. "\n"
end

-- A compare block with no candidates, for a worn item (synthetic).
function M.noneBlock(item)
  local name = string.sub(item.name, 1, 30)
  local row = string.format("%-15s %3d %-30s %10s %7d",
    "** This Item **", item.level, name, tostring(item.id), 0)
  local dash = "--------------- --- ------------------------------ ---------- -------"
  return table.concat({
    "Comparing worn '" .. item.name .. "' to worn/inventory items:",
    "",
    "Wear Location   Lvl Item Description               Object Id    Score",
    dash,
    row,
    dash,
    "No matching items found.",
    "",
    M.PROMPT,
  }, "\n")
end

function M.responses(opts)
  opts = opts or {}
  local P = M.PROMPT
  local eqText = M.eqdataText(opts.offhandFree and { drop = { "shield", "hold" } } or nil)
  local r = {
    wearable = M.fixture("wearable.txt") .. "\n" .. P,
    eqdata = eqText .. "\n" .. P,
    invdata = M.fixture("invdata.txt") .. "\n" .. P,
    ["keyring data"] = "{keyring}\n{/keyring}\n\n" .. P,
    ["invdata 3887193971"] = "{invdata 3887193971}\n{/invdata}\n\n" .. P,
  }
  local w = wearable.parse(M.fixture("wearable.txt"))
  local eq = itemdata.parseEqdata(eqText, w)
  for slot, item in pairs(eq.bySlot) do
    r["compare " .. slot .. " wearable"] = M.noneBlock(item)
  end
  for slot, file in pairs(M.REAL) do
    local text = M.fixture(file)
    if not string.find(text, "%[%d+/%d+hp") then text = text .. "\n" .. P end
    r["compare " .. slot .. " wearable"] = text
  end
  return r
end

return M
