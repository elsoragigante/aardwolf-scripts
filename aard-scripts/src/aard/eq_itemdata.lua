-- aard.eq_itemdata (ported from aard-inveq 0.5.1, inveq.itemdata): parse {eqdata} and {invdata} blocks. Lua 5.1.
--
-- Each data line: objectid,flags,name,level,type,unique,wearloc,timer
-- Names may contain commas, so the first 2 and last 5 fields are taken by
-- position and everything between them is the name.
local util = require("aard.util")
local colors = require("aard.colors")

local M = {}

-- Parse one data line. Returns an item table, or nil if the line doesn't fit.
--   { id, flags, rawName, name, level, type, unique, wearloc, timer }
-- timer is nil when the game sends -1.
function M.parseLine(line)
  line = util.trim(line)
  local fields = util.splitPlain(line, ",")
  if #fields < 8 then return nil end
  local n = #fields
  local id = tonumber(fields[1])
  local level = tonumber(fields[n - 4])
  local itype = tonumber(fields[n - 3])
  local unique = tonumber(fields[n - 2])
  local wearloc = tonumber(fields[n - 1])
  local timer = tonumber(fields[n])
  if not (id and level and itype and unique and wearloc and timer) then
    return nil
  end
  local nameParts = {}
  for i = 3, n - 5 do nameParts[#nameParts + 1] = fields[i] end
  local rawName = table.concat(nameParts, ",")
  return {
    id = id,
    flags = fields[2],
    rawName = rawName,
    name = colors.strip(rawName),
    level = level,
    type = itype,
    unique = unique,
    wearloc = wearloc,
    timer = (timer ~= -1) and timer or nil,
  }
end

-- Shared body for eqdata/invdata.
--   wearableTable (optional): result of inveq.wearable.parse; used to set item.slot.
-- Returns { items = {...}, bySlot = { keyword -> item }, unmapped = {...} }
--   items    : every parsed item whose wearloc is -1 (not worn) or a known slot
--   unmapped : worn items whose wearloc is not in the wearable table (e.g. 33); ignored
local function parseBlock(input, openTag, closeTag, wearableTable)
  local lines = util.toLines(input)
  local result = { items = {}, bySlot = {}, unmapped = {} }
  local blocks = util.blocks(lines, openTag, closeTag)
  for _, block in ipairs(blocks) do
    for _, line in ipairs(block) do
      local item = M.parseLine(line)
      if item then
        if item.wearloc >= 0 and wearableTable then
          item.slot = wearableTable.byNum[item.wearloc]
          if item.slot then
            result.items[#result.items + 1] = item
            result.bySlot[item.slot] = item
          else
            result.unmapped[#result.unmapped + 1] = item
          end
        else
          result.items[#result.items + 1] = item
        end
      end
    end
  end
  return result
end

function M.parseEqdata(input, wearableTable)
  return parseBlock(input, "{eqdata}", "{/eqdata}", wearableTable)
end

function M.parseInvdata(input, wearableTable)
  return parseBlock(input, "{invdata}", "{/invdata}", wearableTable)
end

return M
