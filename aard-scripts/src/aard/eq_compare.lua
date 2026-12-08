-- aard.eq_compare (ported from aard-inveq 0.5.1, inveq.compare): parse the response to `compare <slot> [wearable]`. Lua 5.1.
--
-- Table layout (fixed width, first column 15 chars):
--   Wear Location   Lvl Item Description               Object Id    Score
--   --------------- --- ------------------------------ ---------- -------
--   ** This Item **   1 Neophyte's Glyph-woven Shirt   3941932836      10
--   --------------- --- ------------------------------ ---------- -------
--                    17 a constable badge              4000199195      35
--   Neck2            24 (Polished) The Amulet of Rolac 3999840769      25
--
-- Rows are identified by the trailing object id (8-10 digits) and score.
-- Names are cut off at 30 characters by the game: never key on them.
local util = require("aard.util")

local M = {}

M.THIS_ITEM = "** This Item **"
local DEFAULT_COL1_WIDTH = 15

-- End-of-block detection. Returns:
--   "listed", N   for "[ N items listed ]"
--   "none"        for "No matching items found."
--   "empty", txt  for "You have nothing worn on your <txt>." (may follow a prompt on the same line)
--   nil           otherwise
function M.endMarker(line)
  local n = string.match(line, "^%s*%[%s*(%d+)%s+items?%s+listed%s*%]%s*$")
  if n then return "listed", tonumber(n) end
  if string.find(line, "No matching items found.", 1, true) then return "none" end
  local what = string.match(line, "You have nothing worn on your (.-)%.?%s*$")
  if what then return "empty", what end
  return nil
end

function M.isEnd(line)
  return M.endMarker(line) ~= nil
end

-- True for the header line that starts a compare block.
function M.isStart(line)
  return string.find(line, "^%s*Comparing worn '") ~= nil
end

-- Parse one table row. Returns { col1, level, name, id, score } or nil.
function M.parseRow(line, col1Width)
  col1Width = col1Width or DEFAULT_COL1_WIDTH
  if #line <= col1Width + 1 then return nil end
  if string.sub(line, col1Width + 1, col1Width + 1) ~= " " then return nil end
  local col1 = util.trim(string.sub(line, 1, col1Width))
  if col1 ~= "" and col1 ~= M.THIS_ITEM and not string.find(col1, "^%a[%w ]*$") then
    return nil
  end
  local rest = string.sub(line, col1Width + 2)
  local level, name, id, score = string.match(rest,
    "^%s*(%d+)%s(.-)%s+(%d+)%s+(%-?%d+)%s*$")
  if not level or #id < 8 or #id > 10 then return nil end
  return {
    col1 = col1,
    level = tonumber(level),
    name = util.trim(name),
    id = tonumber(id),
    score = tonumber(score),
  }
end

-- Parse a whole compare response (string or array of lines).
-- Returns:
--   status     "ok" | "none" | "empty" | "incomplete" (no end marker seen)
--   worn       { id, level, score, name } or nil
--   candidates { { id, level, score, name, wornInSlot = "neck2" or nil }, ... }
--   listed     N from "[ N items listed ]" (status ok only)
--   emptySlotText  e.g. "dual wielded" (status empty only)
function M.parse(input)
  local lines = util.toLines(input)
  local result = { status = "incomplete", worn = nil, candidates = {} }
  local col1Width = DEFAULT_COL1_WIDTH
  for i = 1, #lines do
    local line = lines[i]
    local kind, extra = M.endMarker(line)
    if kind == "listed" then
      result.status = "ok"
      result.listed = extra
      break
    elseif kind == "none" then
      result.status = "none"
      break
    elseif kind == "empty" then
      result.status = "empty"
      result.emptySlotText = extra
      break
    end
    local dashes = string.match(line, "^(%-+) %-%-%-")
    if dashes then
      col1Width = #dashes
    else
      local row = M.parseRow(line, col1Width)
      if row then
        if row.col1 == M.THIS_ITEM then
          result.worn = { id = row.id, level = row.level, score = row.score, name = row.name }
        elseif result.worn then
          result.candidates[#result.candidates + 1] = {
            id = row.id, level = row.level, score = row.score, name = row.name,
            wornInSlot = (row.col1 ~= "") and string.lower(row.col1) or nil,
          }
        end
      end
    end
  end
  return result
end

return M
