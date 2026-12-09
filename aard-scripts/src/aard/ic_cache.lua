-- aard.ic_cache (ported from aard-invclean 0.5.0, invclean.cache): parsed invdetails by object id, saved to
-- <profile>/aard-invclean-data/cache.lua. Lua 5.1, no Mudlet APIs (plain io).
--
-- An entry stores the parsed invdetails plus the name, level and type of the
-- invdata row it was fetched for. If a later row for the same id has a
-- different name, level or type, get() returns nil and the item is fetched
-- again.
--
--   local c = cache.new()
--   c:put(item, details, now)
--   c:get(item)            -> details or nil (missing or stale)
--   c:count()
--   c:save(path, now)      -> true | nil, err
--   local c, warning = cache.load(path)   -- never throws; a missing,
--                                         -- corrupt or unreadable file gives
--                                         -- an empty cache (+ warning)
--
-- File: return { version = 1, saved = <seconds>, entries = {
--   ["4001833296"] = { name = ..., level = ..., type = ..., fetched = ...,
--                      details = { ... } }, ... } }
-- Ids are string keys ("%.0f"): they exceed 2^31.
local M = {}

M.VERSION = 1

local Cache = {}
Cache.__index = Cache

local function key(id) return string.format("%.0f", id) end

function M.new()
  return setmetatable({ entries = {}, saved = nil }, Cache)
end

-- The fields of the parsed invdetails worth keeping (no raw lines).
local KEEP = { "id", "level", "typeName", "value", "weight", "wearloc", "flags", "owner",
  "fromclan", "timerText", "timer", "score", "stats", "statmods", "spells", "container", "food" }

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deepCopy(x) end
  return out
end

local function slim(details)
  local out = {}
  for _, k in ipairs(KEEP) do out[k] = deepCopy(details[k]) end
  out.flagSet = {}
  for _, f in ipairs(out.flags or {}) do out.flagSet[f] = true end
  return out
end

function Cache:put(item, details, now)
  if not (item and item.id and details) then return end
  self.entries[key(item.id)] = { name = item.name, level = item.level, type = item.type,
    fetched = now, details = slim(details) }
end

function Cache:get(item)
  local e = item and item.id and self.entries[key(item.id)]
  if not e then return nil end
  if e.name ~= item.name or e.level ~= item.level or e.type ~= item.type then return nil end
  return e.details
end

function Cache:count()
  local n = 0
  for _ in pairs(self.entries) do n = n + 1 end
  return n
end

function Cache:clear()
  self.entries = {}
end

-- Oldest and newest fetch times, for `invclean cache`.
function Cache:span()
  local oldest, newest
  for _, e in pairs(self.entries) do
    local t = tonumber(e.fetched)
    if t then
      if not oldest or t < oldest then oldest = t end
      if not newest or t > newest then newest = t end
    end
  end
  return oldest, newest
end

---------------------------------------------------------------------------
-- Serialization: a Lua table literal with sorted keys.

local function number(n)
  if n == math.floor(n) and n > -1e15 and n < 1e15 then return string.format("%.0f", n) end
  return string.format("%.17g", n)
end

local function ser(v, indent, out)
  local t = type(v)
  if t == "string" then out[#out + 1] = string.format("%q", v)
  elseif t == "number" then out[#out + 1] = number(v)
  elseif t == "boolean" then out[#out + 1] = tostring(v)
  elseif t == "table" then
    local keys = {}
    for k in pairs(v) do
      if type(k) == "string" or type(k) == "number" then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b)
      if type(a) ~= type(b) then return type(a) == "number" end
      return a < b
    end)
    out[#out + 1] = "{\n"
    local inner = indent .. "  "
    for _, k in ipairs(keys) do
      local x = v[k]
      local tx = type(x)
      if tx == "string" or tx == "number" or tx == "boolean" or tx == "table" then
        out[#out + 1] = inner
        if type(k) == "number" then out[#out + 1] = "[" .. number(k) .. "] = "
        else out[#out + 1] = "[" .. string.format("%q", k) .. "] = " end
        ser(x, inner, out)
        out[#out + 1] = ",\n"
      end
    end
    out[#out + 1] = indent .. "}"
  else
    out[#out + 1] = "nil"
  end
end

-- Any table as a Lua literal with sorted keys (also used by invclean.refused).
function M.dump(v)
  local out = {}
  ser(v, "", out)
  return table.concat(out)
end

function M.serialize(c, now)
  local out = { "-- aard-invclean invdetails cache. Safe to delete.\nreturn " }
  ser({ version = M.VERSION, saved = now, entries = c.entries }, "", out)
  out[#out + 1] = "\n"
  return table.concat(out)
end

function Cache:save(path, now)
  self.saved = now
  local f, err = io.open(path, "w")
  if not f then return nil, tostring(err) end
  f:write(M.serialize(self, now))
  f:close()
  return true
end

local function validEntry(e)
  return type(e) == "table" and type(e.name) == "string" and type(e.level) == "number"
    and type(e.type) == "number" and type(e.details) == "table"
end

function M.load(path)
  local c = M.new()
  local f = io.open(path, "r")
  if not f then return c end
  f:close()
  local ok, data = pcall(function()
    local chunk, err = loadfile(path)
    if not chunk then error(err, 0) end
    setfenv(chunk, {})
    return chunk()
  end)
  if not ok then
    return c, "cache.lua unreadable, starting empty: " .. (string.gsub(tostring(data), "[\r\n]+", " "))
  end
  if type(data) ~= "table" or data.version ~= M.VERSION or type(data.entries) ~= "table" then
    return c, "cache.lua has an unexpected format, starting empty"
  end
  local dropped = 0
  for k, e in pairs(data.entries) do
    if type(k) == "string" and validEntry(e) then
      e.details.flagSet = {}
      for _, fl in ipairs(e.details.flags or {}) do e.details.flagSet[fl] = true end
      c.entries[k] = e
    else
      dropped = dropped + 1
    end
  end
  c.saved = tonumber(data.saved)
  if dropped > 0 then
    return c, "cache.lua: " .. dropped .. " bad entr" .. (dropped == 1 and "y" or "ies") .. " ignored"
  end
  return c
end

return M
