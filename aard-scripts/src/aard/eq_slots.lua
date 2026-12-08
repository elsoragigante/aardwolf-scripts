-- aard.eq_slots (ported from aard-inveq 0.5.1, inveq.slots): slot helpers built on the parsed wearable table. Lua 5.1.
local M = {}

-- Slots that emptySlots skips unless the caller passes its own list.
M.defaultIgnore = { "sleeping" }

-- Wear flag (as in the wearable table and invdetails wearloc) -> slot keywords.
-- wearableFlagToSlots("neck", w) -> { "neck1", "neck2" }. Unknown flag -> {}.
function M.wearableFlagToSlots(flag, wearableTable)
  local out = {}
  local list = wearableTable and wearableTable.byFlag[flag]
  if list then
    for i = 1, #list do out[i] = list[i] end
  end
  return out
end

-- Wearable slots with nothing worn, in slot-number order.
--   wearableTable : result of inveq.wearable.parse
--   eqdataItems   : result of inveq.itemdata.parseEqdata, or its .items array
--   ignore        : optional array of slot keywords to skip (default M.defaultIgnore)
function M.emptySlots(wearableTable, eqdataItems, ignore)
  local items = eqdataItems and (eqdataItems.items or eqdataItems) or {}
  local skip = {}
  for _, k in ipairs(ignore or M.defaultIgnore) do skip[k] = true end
  local worn = {}
  for _, item in ipairs(items) do
    local slot = item.slot or wearableTable.byNum[item.wearloc]
    if slot then worn[slot] = true end
  end
  local out = {}
  for _, keyword in ipairs(wearableTable.order) do
    if not worn[keyword] and not skip[keyword] then
      out[#out + 1] = keyword
    end
  end
  return out
end

return M
