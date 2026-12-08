-- aard.eq_wearable (ported from aard-inveq 0.5.1, inveq.wearable): parse the output of the `wearable` command. Lua 5.1.
--
-- Row format:
--   "  5        neck1  [ Worn around neck    ]:             neck"
--   num, slot keyword, [ description ]:, wear flag
local util = require("aard.util")

local M = {}

local ROW = "^%s*(%d+)%s+(%S+)%s+%[%s*(.-)%s*%]:%s*(%S+)%s*$"

-- One table row -> num, keyword, description, wearflag (or nil).
function M.parseRow(line)
  local num, keyword, desc, flag = string.match(line, ROW)
  if not num then return nil end
  return tonumber(num), keyword, desc, flag
end

-- Returns a table:
--   slots  : keyword -> { num = 5, keyword = "neck1", description = "Worn around neck", wearflag = "neck" }
--   byNum  : num -> keyword
--   byFlag : wearflag -> { keyword, ... } in slot-number order
--   order  : { keyword, ... } in slot-number order
function M.parse(input)
  local lines = util.toLines(input)
  local result = { slots = {}, byNum = {}, byFlag = {}, order = {} }
  for i = 1, #lines do
    local num, keyword, desc, flag = M.parseRow(lines[i])
    if num then
      local slot = { num = num, keyword = keyword, description = desc, wearflag = flag }
      result.slots[keyword] = slot
      result.byNum[num] = keyword
      result.order[#result.order + 1] = keyword
    end
  end
  table.sort(result.order, function(a, b)
    return result.slots[a].num < result.slots[b].num
  end)
  for _, keyword in ipairs(result.order) do
    local flag = result.slots[keyword].wearflag
    result.byFlag[flag] = result.byFlag[flag] or {}
    table.insert(result.byFlag[flag], keyword)
  end
  return result
end

return M
