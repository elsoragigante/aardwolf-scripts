-- invclean.refused: object ids a shop refused ("<keeper> is not interested in
-- <name>."), saved to <profile>/aard-invclean-data/refused.lua. The next plan
-- classifies them DISPOSE "shop refused" instead of SELL again. Lua 5.1, no
-- Mudlet APIs (plain io).
--
--   local r = refused.new()
--   r:add(item, keeper, now)   r:has(id)   r:set() -> { ["<id>"] = true }
--   r:count()  r:clear()  r:save(path) -> true | nil, err
--   local r, warning = refused.load(path)   -- never throws
--
-- File: return { version = 1, ids = { ["4001833296"] = { name, level,
--   keeper, at }, ... } }. Delete it (or `invclean refused clear`) to forget.
local cache = require("invclean.cache")

local M = {}
M.VERSION = 1

local R = {}
R.__index = R

local function key(id)
  if type(id) == "number" then return string.format("%.0f", id) end
  return tostring(id)
end

function M.new() return setmetatable({ ids = {} }, R) end

function R:add(item, keeper, now)
  if not (item and item.id) then return end
  self.ids[key(item.id)] = { name = item.name, level = item.level, keeper = keeper, at = now }
end

function R:has(id) return self.ids[key(id)] ~= nil end

function R:set()
  local out = {}
  for k in pairs(self.ids) do out[k] = true end
  return out
end

function R:count()
  local n = 0
  for _ in pairs(self.ids) do n = n + 1 end
  return n
end

function R:clear() self.ids = {} end

function R:save(path)
  local f, err = io.open(path, "w")
  if not f then return nil, tostring(err) end
  f:write("-- aard-invclean: object ids a shop refused. Safe to delete.\nreturn ")
  f:write(cache.dump({ version = M.VERSION, ids = self.ids }))
  f:write("\n")
  f:close()
  return true
end

function M.load(path)
  local r = M.new()
  local f = io.open(path, "r")
  if not f then return r end
  f:close()
  local ok, data = pcall(function()
    local chunk, err = loadfile(path)
    if not chunk then error(err, 0) end
    setfenv(chunk, {})
    return chunk()
  end)
  if not ok or type(data) ~= "table" or data.version ~= M.VERSION or type(data.ids) ~= "table" then
    return r, "refused.lua unreadable or wrong format, starting empty"
  end
  for k, v in pairs(data.ids) do
    if type(k) == "string" and string.find(k, "^%d+$") and type(v) == "table" then r.ids[k] = v end
  end
  return r
end

return M
