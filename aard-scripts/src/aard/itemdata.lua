-- aard.itemdata: parse {invdata}, {invdata <id>}, {keyring} and {eqdata}
-- blocks. Lua 5.1, no Mudlet APIs. Copied from aard-invclean (invclean.itemdata);
-- prompt handling goes through aard.prompt (bonus-indicator prefixes).
--
-- Each data row: objectid,flags,itemname,level,type,unique,wear-loc,timer
-- The name is free text and may contain commas, so the first 2 fields are
-- taken from the left, the last 5 from the right, and everything between is
-- the name.
--
--   itemdata.parseLine(line, containerId) -> item or nil
--   itemdata.parseTag(line)               -> { kind, containerId, closing } or nil
--   itemdata.parse(input)                 -> { blocks = {...}, notes = {...} }
--   itemdata.find(parsed, kind, containerId) -> the first matching block or nil
--
-- item = { id, flags = { K = true, ... }, flagString, rawName, name, level,
--          type, typeName, unique, wearloc, timer, containerId }
--   timer       : seconds until the item crumbles, -1 when it has none
--   containerId : nil for the top level, else the container's object id
local util = require("aard.util")
local colors = require("aard.colors")
local prompt = require("aard.prompt")

local M = {}

-- From `help invdata` (aard-invclean fixtures/00_help_and_early_samples.txt).
M.TYPE_NAMES = {
  [1] = "Light", [2] = "Scroll", [3] = "Wand", [4] = "Stave", [5] = "Weapon",
  [6] = "Treasure", [7] = "Armor", [8] = "Potion", [9] = "Furniture",
  [10] = "Trash", [11] = "Container", [12] = "Drink Container", [13] = "Key",
  [14] = "Food", [15] = "Boat", [16] = "Mob Corpse", [17] = "Player Corpse",
  [18] = "Fountain", [19] = "Pill", [20] = "Portal", [21] = "Beacon",
  [22] = "Gift Card", [23] = "Unused", [24] = "Raw Material", [25] = "Campfire",
  [26] = "Forge", [27] = "Runestone",
}

M.CONTAINER = 11
M.KEY = 13

-- Flag letters from `help invdata`.
M.FLAG_NAMES = {
  N = "Nolocate", K = "Kept", M = "Magical", H = "Humming", I = "Invis",
  G = "Glowing", C = "Cursed", E = "Envenomed", T = "Tempered", W = "Weakened",
}

function M.typeName(n)
  return M.TYPE_NAMES[n] or ("Type " .. tostring(n))
end

local function flagSet(s)
  local set = {}
  for c in string.gmatch(s or "", "%a") do set[c] = true end
  return set
end

-- Parse one data row. Returns an item table, or nil if the line doesn't fit.
function M.parseLine(line, containerId)
  if type(line) ~= "string" then return nil end
  line = util.trim(line)
  local fields = util.splitPlain(line, ",")
  local n = #fields
  if n < 8 then return nil end
  local id = tonumber(fields[1])
  local level = tonumber(fields[n - 4])
  local itype = tonumber(fields[n - 3])
  local unique = tonumber(fields[n - 2])
  local wearloc = tonumber(fields[n - 1])
  local timer = tonumber(fields[n])
  if not (id and level and itype and unique and wearloc and timer) then
    return nil
  end
  if not string.find(fields[2], "^%a*$") then return nil end
  local nameParts = {}
  for i = 3, n - 5 do nameParts[#nameParts + 1] = fields[i] end
  local rawName = table.concat(nameParts, ",")
  return {
    id = id,
    flags = flagSet(fields[2]),
    flagString = fields[2],
    rawName = rawName,
    name = colors.strip(rawName),
    level = level,
    type = itype,
    typeName = M.typeName(itype),
    unique = unique,
    wearloc = wearloc,
    timer = timer,
    containerId = containerId,
  }
end

-- A block tag on its own, or after a prompt on the same line.
--   "{invdata}"            -> { kind = "invdata" }
--   "{invdata 3887193971}" -> { kind = "invdata", containerId = 3887193971 }
--   "[...] > {keyring}"    -> { kind = "keyring" }
--   "{/invdata}"           -> { kind = "invdata", closing = true }
function M.parseTag(line, promptPattern)
  local body = util.trim((prompt.strip(line, promptPattern)))
  local close = string.match(body, "^{/(%a+)}$")
  if close then return { kind = close, closing = true } end
  local kind, id = string.match(body, "^{(%a+)%s+(%d+)}$")
  if kind then return { kind = kind, containerId = tonumber(id) } end
  kind = string.match(body, "^{(%a+)}$")
  if kind then return { kind = kind } end
  return nil
end

local BLOCK_KINDS = { invdata = true, keyring = true, eqdata = true }

-- Parse every block in the input (a string or an array of lines). Lines
-- outside blocks (prompts, command echoes, other output) are ignored; a line
-- inside a block that is not a row is skipped and noted. Never throws.
-- Returns { blocks = { { kind, containerId, items, closed }, ... }, notes }
function M.parse(input)
  local result = { blocks = {}, notes = {} }
  local ok, err = pcall(function()
    local lines = util.toLines(input)
    local current
    for i, line in ipairs(lines) do
      local tag = M.parseTag(line)
      if tag and BLOCK_KINDS[tag.kind] then
        if tag.closing then
          if current then
            current.closed = true
            result.blocks[#result.blocks + 1] = current
            current = nil
          end
        else
          if current then
            result.notes[#result.notes + 1] = "line " .. i .. ": block {" .. current.kind
              .. "} not closed"
            result.blocks[#result.blocks + 1] = current
          end
          current = { kind = tag.kind, containerId = tag.containerId, items = {}, closed = false }
        end
      elseif current then
        local item = M.parseLine((prompt.strip(line)), current.containerId)
        if item then
          current.items[#current.items + 1] = item
        elseif util.trim(line) ~= "" then
          result.notes[#result.notes + 1] = "line " .. i .. ": not a data row"
        end
      end
    end
    if current then
      result.notes[#result.notes + 1] = "block {" .. current.kind .. "} not closed"
      result.blocks[#result.blocks + 1] = current
    end
  end)
  if not ok then result.notes[#result.notes + 1] = "error: " .. tostring(err) end
  return result
end

-- The first block of `kind` with the given container id (nil: top level).
function M.find(parsed, kind, containerId)
  for _, b in ipairs((parsed and parsed.blocks) or {}) do
    if b.kind == kind and b.containerId == containerId then return b end
  end
  return nil
end

return M
