-- aard.ic_invdetails (ported from aard-invclean 0.5.0, invclean.invdetails): parse {invdetails} ... {/invdetails} blocks. Lua 5.1,
-- no Mudlet APIs. Session 1 only parses: the package does not send
-- invdetails yet (planned for Session 2).
--
-- {invheader} split on "|", KEEPING empty fields (14 fields seen in every
-- capture, one more reserved field than `help invdetails` lists):
--   1 id | 2 level | 3 type name | 4 value | 5 weight | 6 wearloc | 7 flags
--   (", " separated) | 8 owner | 9 fromclan | 10 timer text | 11 reserved1
--   (2 or 1 on armor, meaning unknown) | 12-13 reserved | 14 score
--
-- Tags after the header:
--   {statmod}Name|value   -> item.statmods (list) and item.stats (name -> sum)
--   {spells}a|b|c|d|e|f|g -> item.spells = { raw = {...}, level, spellNumbers }
--   {container}a|...|g    -> item.container = { raw = {...}, capacity, ... }
--   {food}N               -> item.food = { raw = N }
--   anything else         -> item.other = { { tag, body }, ... } (never an error)
--
--   invdetails.parse(input)      -> { items = {...}, notes = {...} }
--   invdetails.parseBlock(lines) -> item
--   invdetails.parseHeader(body) -> header fields
--   invdetails.timerSeconds(text) -> seconds or nil
local util = require("aard.ic_util")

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

local function numbers(body)
  local out = {}
  for i, f in ipairs(util.splitPlain(body or "", "|")) do
    out[i] = tonumber(util.trim(f))
  end
  return out
end

-- "Expires in 7 days and 14:08:31" -> 653311. Also accepts "1 day",
-- and a bare "Expires in 14:08:31". nil when the text does not match.
function M.timerSeconds(text)
  if not text then return nil end
  local d, h, m, s = string.match(text, "^%s*Expires in (%d+) days? and (%d+):(%d+):(%d+)%s*$")
  if d then
    return tonumber(d) * 86400 + tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
  end
  h, m, s = string.match(text, "^%s*Expires in (%d+):(%d+):(%d+)%s*$")
  if h then
    return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
  end
  return nil
end

function M.parseHeader(body)
  local f = util.splitPlain(body or "", "|")
  local flags = splitFlags(f[7])
  local flagSet = {}
  for _, fl in ipairs(flags) do flagSet[fl] = true end
  local timerText = blankToNil(f[10])
  return {
    id = tonumber(f[1]),
    level = tonumber(f[2]),
    typeName = blankToNil(f[3]),
    value = tonumber(f[4]),
    weight = tonumber(f[5]),
    wearloc = blankToNil(f[6]),
    flags = flags,
    flagSet = flagSet,
    owner = blankToNil(f[8]),
    fromclan = blankToNil(f[9]),
    timerText = timerText,
    timer = M.timerSeconds(timerText),  -- seconds, nil when no timer or unknown text
    reserved1 = blankToNil(f[11]),      -- meaning unknown; ignored
    score = tonumber(f[14]),
    fieldCount = #f,
    raw = f,
  }
end

-- TENTATIVE reading of {spells}1|20|24|24|24|0|0 (see docs/formats.md):
-- field 2 is the spell level, fields 3..7 are spell numbers, 0 = empty slot.
-- The leading field (always 1 so far) is unexplained. Not confirmed.
local function spells(body)
  local raw = numbers(body)
  local list = {}
  for i = 3, 7 do
    local n = raw[i]
    if n and n ~= 0 then list[#list + 1] = n end
  end
  return { raw = raw, level = raw[2], spellNumbers = list, tentative = true }
end

-- INFERRED reading of {container}300|20|14|6|12|7|80 (see docs/formats.md).
local CONTAINER_FIELDS = {
  "capacity", "heaviestItem", "holding", "itemsInside", "totalWeight", "burden", "weightPercent",
}
local function container(body)
  local raw = numbers(body)
  local t = { raw = raw, inferred = true }
  for i, name in ipairs(CONTAINER_FIELDS) do t[name] = raw[i] end
  return t
end

-- Parse one block's lines (without the {invdetails} tags). Never throws.
function M.parseBlock(lines)
  local item = { statmods = {}, stats = {}, other = {}, notes = {} }
  for _, line in ipairs(lines or {}) do
    line = util.trim((util.stripPrompt(line)))
    local tag, body = string.match(line, "^{([%w_]+)}(.*)$")
    if tag == "invheader" then
      for k, v in pairs(M.parseHeader(body)) do item[k] = v end
      if item.fieldCount ~= 14 then
        item.notes[#item.notes + 1] = "invheader has " .. item.fieldCount .. " fields, expected 14"
      end
    elseif tag == "statmod" then
      local name, value = string.match(body, "^(.-)|(%-?%d+)%s*$")
      if name then
        value = tonumber(value)
        item.statmods[#item.statmods + 1] = { name = name, value = value }
        item.stats[name] = (item.stats[name] or 0) + value
      else
        item.other[#item.other + 1] = { tag = tag, body = body }
      end
    elseif tag == "spells" then
      item.spells = spells(body)
    elseif tag == "container" then
      item.container = container(body)
    elseif tag == "food" then
      item.food = { raw = tonumber(util.trim(body)), text = body }
    elseif tag then
      item.other[#item.other + 1] = { tag = tag, body = body }
    elseif line ~= "" then
      item.notes[#item.notes + 1] = "ignored line: " .. line
    end
  end
  return item
end

-- Parse every invdetails block in the input (a string or an array of lines).
-- The opening tag may follow a prompt on the same line.
function M.parse(input)
  local result = { items = {}, notes = {} }
  local ok, err = pcall(function()
    local current
    for _, line in ipairs(util.toLines(input)) do
      local body = util.trim((util.stripPrompt(line)))
      if body == "{invdetails}" then
        if current then
          result.notes[#result.notes + 1] = "{invdetails} not closed"
          result.items[#result.items + 1] = M.parseBlock(current)
        end
        current = {}
      elseif body == "{/invdetails}" then
        if current then result.items[#result.items + 1] = M.parseBlock(current) end
        current = nil
      elseif current then
        current[#current + 1] = line
      end
    end
    if current then result.notes[#result.notes + 1] = "{invdetails} not closed at end of input" end
  end)
  if not ok then result.notes[#result.notes + 1] = "error: " .. tostring(err) end
  return result
end

return M
