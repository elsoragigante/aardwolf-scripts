-- aard.ic_showskill (ported from aard-invclean 0.5.0, invclean.showskill): read spell numbers and names from `showskill <n>`.
-- Lua 5.1, no Mudlet APIs. Parse only in Session 1 (the package does not
-- send showskill; Session 4 plans a cache of spell names).
--
--   showskill.parseHeader("      Levels for Cure critical (Sn: 24)   (Nofail Spell)")
--     -> { sn = 24, name = "Cure critical" }
--   showskill.parse(input) -> { { sn, name }, ... } for every header in the input
local util = require("aard.ic_util")

local M = {}

function M.parseHeader(line)
  if type(line) ~= "string" then return nil end
  local s = util.stripPrompt(line)
  local name, sn = string.match(s, "Levels for (.-) %(Sn:%s*(%d+)%)")
  if not name then return nil end
  return { sn = tonumber(sn), name = util.trim(name) }
end

function M.parse(input)
  local out = {}
  local ok = pcall(function()
    for _, line in ipairs(util.toLines(input)) do
      local h = M.parseHeader(line)
      if h then out[#out + 1] = h end
    end
  end)
  if not ok then return out end
  return out
end

return M
