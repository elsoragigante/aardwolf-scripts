-- aard.ic_marks (ported from aard-invclean 0.5.0, invclean.marks): local marks per object id, saved to
-- <profile>/aard-invclean-data/marks.lua. Lua 5.1, no Mudlet APIs (plain io).
-- Marking sends nothing to the game.
--
-- Entry: { name, level, type, kind, reason, time, keeper }
--   kind "dispose": marked for disposal (`invclean dispose` drops and
--     sacrifices it). reason: "user", "refused by <keeper>" (manual), or the
--     automatic "nosell", "value 0", "rule" (re-derived on every scan).
--   kind "refused": a shop refused it ("<keeper> is not interested in ...").
--     keeper and time remembered. Not a disposal mark.
--
--   local m = marks.new()
--   m:markDispose(item, reason, now)   m:markRefused(item, keeper, now)
--   m:get(id)  m:remove(id)  m:count()  m:clear()  m.entries (by "<id>")
--   m:cleanup(scanResult)  -> n removed (ids not carried at top level; dispose
--                             marks of items now kept)
--   m:syncAuto(auto, now)  -> changed; auto = { ["<id>"] = { item, reason } }
--   m:summary()            -> { dispose = { [reason] = n }, refused = n, total = n }
--   m:save(path) -> true | nil, err
--   local m, warning = marks.load(path)    -- never throws
local cache = require("aard.ic_cache")

local M = {}
M.VERSION = 1

-- Reasons set automatically from the item's details or the rules.
M.AUTO = { nosell = true, ["value 0"] = true, rule = true }

function M.isManual(reason)
  return reason == "user" or (type(reason) == "string" and string.sub(reason, 1, 11) == "refused by ")
end

local function key(id)
  if type(id) == "number" then return string.format("%.0f", id) end
  return tostring(id)
end
M.key = key

local Marks = {}
Marks.__index = Marks

function M.new() return setmetatable({ entries = {} }, Marks) end

local function entry(item, kind, reason, now, keeper)
  return { name = item.name, level = item.level, type = item.type, kind = kind,
    reason = reason, time = now, keeper = keeper }
end

function Marks:get(id) return self.entries[key(id)] end

function Marks:markDispose(item, reason, now)
  if not (item and item.id) then return end
  local old = self.entries[key(item.id)]
  self.entries[key(item.id)] = entry(item, "dispose", reason, now, old and old.keeper)
end

-- A refusal never replaces a disposal mark.
function Marks:markRefused(item, keeper, now)
  if not (item and item.id) then return end
  local old = self.entries[key(item.id)]
  if old and old.kind == "dispose" then return end
  self.entries[key(item.id)] = entry(item, "refused", "refused by " .. tostring(keeper), now, keeper)
end

function Marks:remove(id)
  local had = self.entries[key(id)] ~= nil
  self.entries[key(id)] = nil
  return had
end

function Marks:count()
  local n = 0
  for _ in pairs(self.entries) do n = n + 1 end
  return n
end

function Marks:clear() self.entries = {} end

-- After a fresh scan: forget ids no longer carried at the top level, and
-- dispose marks of items that are now kept.
function Marks:cleanup(scanResult)
  if not (scanResult and scanResult.inventory) then return 0 end
  local carried = {}
  for _, item in ipairs(scanResult.inventory) do carried[key(item.id)] = item end
  local removed = 0
  for k, e in pairs(self.entries) do
    local item = carried[k]
    if not item then
      self.entries[k] = nil
      removed = removed + 1
    elseif e.kind == "dispose" and item.flags and item.flags.K then
      self.entries[k] = nil
      removed = removed + 1
    end
  end
  return removed
end

-- Make the stored automatic marks match `auto` (computed from the current
-- details and rules). Manual marks are never touched.
function Marks:syncAuto(auto, now)
  local changed = false
  for k, e in pairs(self.entries) do
    if e.kind == "dispose" and M.AUTO[e.reason] and not auto[k] then
      self.entries[k] = nil
      changed = true
    end
  end
  for k, a in pairs(auto) do
    local e = self.entries[k]
    if not (e and e.kind == "dispose" and (M.isManual(e.reason) or e.reason == a.reason)) then
      self:markDispose(a.item, a.reason, now)
      changed = true
    end
  end
  return changed
end

function Marks:summary()
  local s = { dispose = {}, refused = 0, total = 0 }
  for _, e in pairs(self.entries) do
    s.total = s.total + 1
    if e.kind == "refused" then
      s.refused = s.refused + 1
    else
      s.dispose[e.reason] = (s.dispose[e.reason] or 0) + 1
    end
  end
  return s
end

function Marks:save(path)
  local f, err = io.open(path, "w")
  if not f then return nil, tostring(err) end
  f:write("-- aard-invclean marks (dispose marks and shop refusals). Edit with `invclean mark/unmark`.\nreturn ")
  f:write(cache.dump({ version = M.VERSION, entries = self.entries }))
  f:write("\n")
  f:close()
  return true
end

local KINDS = { dispose = true, refused = true }

local function valid(k, e)
  return type(k) == "string" and string.find(k, "^%d+$") ~= nil and type(e) == "table"
    and KINDS[e.kind] and type(e.name) == "string" and type(e.level) == "number"
    and type(e.type) == "number" and type(e.reason) == "string"
end

function M.load(path)
  local m = M.new()
  local f = io.open(path, "r")
  if not f then return m end
  f:close()
  local ok, data = pcall(function()
    local chunk, err = loadfile(path)
    if not chunk then error(err, 0) end
    setfenv(chunk, {})
    return chunk()
  end)
  if not ok or type(data) ~= "table" or data.version ~= M.VERSION or type(data.entries) ~= "table" then
    return m, "marks.lua unreadable or in an unexpected format: ignored, starting with no marks"
  end
  local dropped = 0
  for k, e in pairs(data.entries) do
    if valid(k, e) then m.entries[k] = e else dropped = dropped + 1 end
  end
  if dropped > 0 then
    return m, "marks.lua: " .. dropped .. " bad entr" .. (dropped == 1 and "y" or "ies") .. " ignored"
  end
  return m
end

return M
