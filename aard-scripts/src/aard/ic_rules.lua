-- aard.ic_rules (ported from aard-invclean 0.5.0, invclean.rules): the user's rules file for `invclean plan`. Lua 5.1, no
-- Mudlet APIs (plain io for reading and writing the file).
--
-- <profile>/aard-invclean-data/rules.lua returns a table:
--   protectNames  = { "fishing permit", "pat:^a gate key$" }  -- never planned
--   sellNames     = { ... }      -- planned for SELL (after the protections)
--   disposeNames  = { ... }      -- planned for DISPOSE (after the protections)
--   sellTypes     = { 10 }       -- type numbers planned for SELL
--   gearPolicy    = "review"     -- or "sell"
-- optional overrides (replace the defaults entirely):
--   protectedTypes, consumableTypes, gearTypes, reviewTypes  (lists of type numbers)
--
-- Name entries: case-insensitive substring of the clean item name; an entry
-- starting with "pat:" is a Lua pattern matched against the clean name as is.
--
--   rules.defaults()               -> a fresh rules table
--   rules.validate(t)              -> rules, nil  |  nil, "one-line reason"
--   rules.load(path)               -> rules, message (message: nil when the
--                                     file loaded; else why defaults are used)
--   rules.ensureFile(path, mkdir)  -> true when the template was written
--   rules.matchName(name, list)    -> the matching entry or nil
--   rules.summary(r)               -> short lines for `invclean rules`
local M = {}

-- "school bus", not "bus": names match as substrings, and "bus" alone also
-- matches "a businesslike skirt" (the loot in fixture 04).
M.DEFAULT_PROTECT_NAMES = {
  "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus",
}
-- 11 Container, 13 Key, 15 Boat, 16 Mob Corpse, 17 Player Corpse, 18 Fountain,
-- 20 Portal, 21 Beacon, 22 Gift Card, 23 Unused, 24 Raw Material, 25 Campfire,
-- 26 Forge, 27 Runestone
M.DEFAULT_PROTECTED_TYPES = { 11, 13, 15, 16, 17, 18, 20, 21, 22, 23, 24, 25, 26, 27 }
-- 2 Scroll, 3 Wand, 4 Stave, 8 Potion, 12 Drink Container, 14 Food, 19 Pill
M.DEFAULT_CONSUMABLE_TYPES = { 2, 3, 4, 8, 12, 14, 19 }
-- 1 Light, 5 Weapon, 7 Armor
M.DEFAULT_GEAR_TYPES = { 1, 5, 7 }
-- 6 Treasure, 9 Furniture, 10 Trash
M.DEFAULT_REVIEW_TYPES = { 6, 9, 10 }

M.NAME_LISTS = { "protectNames", "sellNames", "disposeNames" }
M.TYPE_LISTS = { "sellTypes", "protectedTypes", "consumableTypes", "gearTypes", "reviewTypes" }
M.POLICIES = { review = true, sell = true }

local function copy(list)
  local out = {}
  for i, v in ipairs(list) do out[i] = v end
  return out
end

function M.defaults()
  return {
    protectNames = copy(M.DEFAULT_PROTECT_NAMES),
    sellNames = {},
    disposeNames = {},
    sellTypes = {},
    gearPolicy = "review",
    protectedTypes = copy(M.DEFAULT_PROTECTED_TYPES),
    consumableTypes = copy(M.DEFAULT_CONSUMABLE_TYPES),
    gearTypes = copy(M.DEFAULT_GEAR_TYPES),
    reviewTypes = copy(M.DEFAULT_REVIEW_TYPES),
  }
end

-- A list: a table whose keys are exactly 1..n.
local function isList(t)
  if type(t) ~= "table" then return false end
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local KNOWN = { gearPolicy = true }
for _, k in ipairs(M.NAME_LISTS) do KNOWN[k] = true end
for _, k in ipairs(M.TYPE_LISTS) do KNOWN[k] = true end

-- Check a table read from the file and merge it over the defaults.
-- Returns rules, nil, warnings  or  nil, reason.
-- Unknown keys are warnings (ignored); any wrong value is an error.
function M.validate(t)
  if type(t) ~= "table" then
    return nil, "the file must return a table, got " .. type(t)
  end
  local r = M.defaults()
  local warnings = {}
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for _, k in ipairs(keys) do
    if not KNOWN[k] then warnings[#warnings + 1] = "unknown key '" .. k .. "' ignored" end
  end
  for _, k in ipairs(M.NAME_LISTS) do
    local v = t[k]
    if v ~= nil then
      if not isList(v) then return nil, k .. " must be a list of strings" end
      for i, s in ipairs(v) do
        if type(s) ~= "string" or s == "" or s == "pat:" then
          return nil, string.format("%s[%d] must be a non-empty string", k, i)
        end
        if string.sub(s, 1, 4) == "pat:" then
          local ok, err = pcall(string.find, "", string.sub(s, 5))
          if not ok then
            return nil, string.format("%s[%d] is not a valid Lua pattern: %s", k, i,
              (string.gsub(tostring(err), "^.-:%d+: ", "")))
          end
        end
      end
      r[k] = copy(v)
    end
  end
  for _, k in ipairs(M.TYPE_LISTS) do
    local v = t[k]
    if v ~= nil then
      if not isList(v) then return nil, k .. " must be a list of type numbers" end
      for i, n in ipairs(v) do
        if type(n) ~= "number" or n ~= math.floor(n) or n < 1 then
          return nil, string.format("%s[%d] must be a type number", k, i)
        end
      end
      r[k] = copy(v)
    end
  end
  if t.gearPolicy ~= nil then
    if not M.POLICIES[t.gearPolicy] then
      return nil, 'gearPolicy must be "review" or "sell"'
    end
    r.gearPolicy = t.gearPolicy
  end
  return r, nil, warnings
end

local function oneLine(s)
  s = string.gsub(tostring(s), "[\r\n]+", " ")
  return s
end

-- Read the file in an empty environment (no functions reachable).
-- Returns rules, message, warnings. message is nil when the file loaded and
-- validated; otherwise the defaults are returned with a one-line reason.
function M.load(path)
  local f = io.open(path, "r")
  if not f then
    return M.defaults(), "rules.lua not found; using defaults"
  end
  f:close()
  local chunk, err = loadfile(path)
  if not chunk then
    return M.defaults(), "rules.lua has an error, using defaults: " .. oneLine(err)
  end
  local env = {}
  setfenv(chunk, env)
  local ok, ret = pcall(chunk)
  if not ok then
    return M.defaults(), "rules.lua failed to run, using defaults: " .. oneLine(ret)
  end
  if ret == nil then ret = env end
  local r, why, warnings = M.validate(ret)
  if not r then
    return M.defaults(), "rules.lua: " .. why .. "; using defaults"
  end
  return r, nil, warnings
end

M.TEMPLATE = [==[
-- aard-invclean rules, read again by every `invclean plan`.
-- This file is Lua: it must return one table. If it has an error, invclean
-- says so in one line and uses the defaults instead.
--
-- Names: case-insensitive part of the item name ("permit" matches
-- "a fishing permit"). Careful with short words: "bus" would also match
-- "a businesslike skirt", hence "school bus" below. An entry starting with
-- "pat:" is a Lua pattern, matched against the name as it is:
-- "pat:^a gate key$".
--
-- Order (first match wins): kept (K) > protectNames > unique/held > owned >
-- protected types > no details > consumables > your disposal marks >
-- nosell or value 0 (marked for disposal) > sellNames > disposeNames
-- (marked for disposal) > shop refusals > gear > sellTypes > review.
-- Items inside bags are never planned.
return {
  -- Never planned, whatever else matches.
  protectNames = {
    "fishing permit",
    "entry pass",
    "Pet Store Employee ID Card",
    "Newbie Guide",
    "portal",
    "school bus",
  },

  -- Planned for SELL (protections above still win).
  sellNames = {
  },

  -- Marked for disposal automatically (`invclean dispose` drops and
  -- sacrifices marked items after a confirmation). Protections and
  -- consumables still win.
  disposeNames = {
  },

  -- Type numbers planned for SELL, e.g. { 10 } for Trash.
  -- 1 Light, 5 Weapon, 6 Treasure, 7 Armor, 9 Furniture, 10 Trash
  sellTypes = {
  },

  -- Gear (Light, Weapon, Armor): "review" lists it under GEAR to compare
  -- with eqcheck first; "sell" plans it for SELL.
  gearPolicy = "review",

  -- Optional overrides of the type lists (they replace the defaults):
  -- protectedTypes  = { 11, 13, 15, 16, 17, 18, 20, 21, 22, 23, 24, 25, 26, 27 },
  -- consumableTypes = { 2, 3, 4, 8, 12, 14, 19 },
  -- gearTypes       = { 1, 5, 7 },
  -- reviewTypes     = { 6, 9, 10 },
}
]==]

-- Write the template when the file does not exist. mkdir(dir) creates the
-- folder (lfs.mkdir in Mudlet). Returns true when written, false when the
-- file already existed, nil and an error when it could not be written.
function M.ensureFile(path, mkdir)
  local f = io.open(path, "r")
  if f then f:close() return false end
  local dir = string.match(path, "^(.*)[/\\][^/\\]+$")
  if dir and mkdir then pcall(mkdir, dir) end
  local out, err = io.open(path, "w")
  if not out then return nil, tostring(err) end
  out:write(M.TEMPLATE)
  out:close()
  return true
end

-- The first entry of `list` matching the clean name, or nil.
function M.matchName(name, list)
  if type(name) ~= "string" then return nil end
  local lower = string.lower(name)
  for _, entry in ipairs(list or {}) do
    if string.sub(entry, 1, 4) == "pat:" then
      local ok, found = pcall(string.find, name, string.sub(entry, 5))
      if ok and found then return entry end
    elseif string.find(lower, string.lower(entry), 1, true) then
      return entry
    end
  end
  return nil
end

function M.summary(r)
  local function names(list)
    if #list == 0 then return "none" end
    local out = {}
    for _, s in ipairs(list) do out[#out + 1] = '"' .. s .. '"' end
    return table.concat(out, ", ")
  end
  local function nums(list)
    if #list == 0 then return "none" end
    local out = {}
    for _, n in ipairs(list) do out[#out + 1] = tostring(n) end
    return table.concat(out, " ")
  end
  return {
    "protectNames: " .. names(r.protectNames),
    "sellNames: " .. names(r.sellNames),
    "disposeNames: " .. names(r.disposeNames),
    "sellTypes: " .. nums(r.sellTypes) .. "; gearPolicy: " .. r.gearPolicy,
    "types: protected " .. nums(r.protectedTypes) .. "; consumable " .. nums(r.consumableTypes)
      .. "; gear " .. nums(r.gearTypes) .. "; review " .. nums(r.reviewTypes),
  }
end

return M
