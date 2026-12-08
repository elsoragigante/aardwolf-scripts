-- aard.eq_invdetails (ported from aard-inveq 0.5.1, inveq.invdetails): parse {invdetails} ... {/invdetails} blocks. Lua 5.1.
--
-- {invheader} is pipe-delimited by position:
--   1 objectid | 2 level | 3 type | 4 value | 5 weight | 6 wearloc | 7 flags |
--   8 owner | 9 clan | 10 timer | 11 unknown | 12 ? | 13 ? | 14 score
-- wearloc is a wear-flag name ("head", "torso", "wield"), blank if not wearable.
-- Field 11 and fields 12-13 are not interpreted.
local util = require("aard.util")

local M = {}

local function blankToNil(s)
  if s == nil or util.trim(s) == "" then return nil end
  return s
end

local function splitFlags(s)
  local out = {}
  for flag in string.gmatch(s or "", "[^,]+") do
    flag = util.trim(flag)
    if flag ~= "" then out[#out + 1] = flag end
  end
  return out
end

function M.parseHeader(body)
  local f = util.splitPlain(body, "|")
  local flags = splitFlags(f[7])
  local flagSet = {}
  for _, fl in ipairs(flags) do flagSet[fl] = true end
  return {
    id = tonumber(f[1]),
    level = tonumber(f[2]),
    type = f[3],
    value = tonumber(f[4]),
    weight = tonumber(f[5]),
    wearloc = blankToNil(f[6]),
    flags = flags,
    flagSet = flagSet,
    owner = blankToNil(f[8]),
    clan = blankToNil(f[9]),
    timer = tonumber(f[10]),
    score = tonumber(f[14]),
    raw = f,
  }
end

-- Parse one block's lines (without the {invdetails} tags).
-- Returns { header fields..., statmods = { {name, value}, ... }, stats = { name -> value },
--           weapon = { weapontype, avgdamage, damtype, raw } or nil, containers = { raw, ... } }
function M.parseBlock(lines)
  local item = { statmods = {}, stats = {}, containers = {}, other = {} }
  for _, line in ipairs(lines) do
    line = util.trim(line)
    local tag, body = string.match(line, "^{(%w+)}(.*)$")
    if tag == "invheader" then
      for k, v in pairs(M.parseHeader(body)) do item[k] = v end
    elseif tag == "statmod" then
      local name, value = string.match(body, "^(.-)|(%-?%d+)%s*$")
      if name then
        value = tonumber(value)
        item.statmods[#item.statmods + 1] = { name = name, value = value }
        item.stats[name] = (item.stats[name] or 0) + value
      end
    elseif tag == "weapon" then
      local f = util.splitPlain(body, "|")
      item.weapon = {
        weapontype = f[1],
        avgdamage = tonumber(f[2]),
        damtype = f[3],
        raw = f,
      }
    elseif tag == "container" then
      item.containers[#item.containers + 1] = body
    elseif line ~= "" then
      item.other[#item.other + 1] = line
    end
  end
  return item
end

-- Parse every invdetails block in the input. Returns an array of items.
function M.parse(input)
  local lines = util.toLines(input)
  local out = {}
  for _, block in ipairs(util.blocks(lines, "{invdetails}", "{/invdetails}")) do
    out[#out + 1] = M.parseBlock(block)
  end
  return out
end

return M
