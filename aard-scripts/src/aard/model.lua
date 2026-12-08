-- aard.model: the inventory model. Pure Lua 5.1, no Mudlet APIs.
--
-- One table of items keyed by object id (a Lua number). Each item:
--   id, flags (set: { K = true, H = true }), flagString, rawName (color codes
--   as received), name (colors stripped), level, type, typeName, unique,
--   wearloc (-1 when not worn), timerAt (absolute expiry in clock() seconds,
--   computed when the timer was read; nil when the timer is -1),
--   containerId (nil at top level), onKeyring (bool), source ("invdata" |
--   "eqdata" | "keyring" | "invitem" | "event"), dirty (bool: needs a
--   refresh), updatedAt, seq (first-seen order, for stable views).
--
-- Locations (exactly one per item):
--   worn     wearloc ~= -1 (top level)
--   keyring  onKeyring
--   bag      containerId ~= nil
--   carried  top level, not worn, not on the keyring
--
-- Counters:
--   generation      +1 on ANY change
--   gearGeneration  +1 only when the gear signature changes: an item worn or
--                   removed, a wearable-type item (M.GEAR_TYPES) added,
--                   removed, moved in or out of a bag/keyring, or its level
--                   changed; or the character level (setCharLevel).
--
-- Every change notifies the listeners: fn(changeType, ids, info) where info
-- = { generation, gearGeneration, gear = bool }. Listener errors are caught.
local colors = require("aard.colors")
local itemdata = require("aard.itemdata")

local M = {}

-- Types an item can be worn as: Light, Weapon, Treasure (jewelry), Armor.
-- (A held item of any other type is still covered: worn items always count.)
M.GEAR_TYPES = { [1] = true, [5] = true, [6] = true, [7] = true }

local Model = {}
Model.__index = Model

function M.new(opts)
  opts = opts or {}
  local m = setmetatable({
    clock = opts.clock or os.time,
    timerTolerance = opts.timerTolerance or 120,
    items = {},
    vault = {},          -- id -> last known item, after action 9
    nextSeq = 0,
    generation = 0,
    gearGeneration = 0,
    charLevel = nil,
    seededAt = nil,      -- last full scan
    verifiedAt = nil,    -- last full scan or verify
    uncertain = false,   -- an unknown/malformed event was seen: next verify rescans
    uncertainWhy = nil,
    needsRefresh = false,
    listeners = {},
    gearSig = "",
  }, Model)
  m.gearSig = m:gearSignature()
  return m
end

---------------------------------------------------------------------------
-- Items

local function flagString(set)
  local t = {}
  for c in pairs(set or {}) do t[#t + 1] = c end
  table.sort(t)
  return table.concat(t)
end
M.flagString = flagString

local function copyItem(it)
  if not it then return nil end
  local c = {}
  for k, v in pairs(it) do c[k] = v end
  local f = {}
  for k, v in pairs(it.flags or {}) do f[k] = v end
  c.flags = f
  return c
end
M.copyItem = copyItem

function M.location(it)
  if it.onKeyring then return "keyring" end
  if it.containerId then return "bag" end
  if it.wearloc and it.wearloc ~= -1 then return "worn" end
  return "carried"
end

function Model:nextSeqNo()
  self.nextSeq = self.nextSeq + 1
  return self.nextSeq
end

-- An item from a parsed data row (aard.itemdata.parseLine).
-- loc = { containerId, onKeyring }, source = "invdata" | ...
function Model:fromRow(row, source, loc, now)
  loc = loc or {}
  local timerAt
  if row.timer and row.timer >= 0 then timerAt = math.floor(now + row.timer) end
  return {
    id = row.id,
    flags = copyItem({ flags = row.flags }).flags,
    flagString = row.flagString,
    rawName = row.rawName,
    name = row.name or colors.strip(row.rawName or ""),
    level = row.level,
    type = row.type,
    typeName = row.typeName or itemdata.typeName(row.type),
    unique = row.unique,
    wearloc = row.wearloc,
    timerAt = timerAt,
    containerId = loc.containerId,
    onKeyring = loc.onKeyring and true or false,
    source = source,
    dirty = false,
    updatedAt = now,
  }
end

---------------------------------------------------------------------------
-- Change bookkeeping

function Model:gearSignature()
  local parts = {}
  for id, it in pairs(self.items) do
    if M.GEAR_TYPES[it.type] or (it.wearloc and it.wearloc ~= -1) then
      parts[#parts + 1] = string.format("%.0f:%s:%s:%s:%s", id, tostring(it.wearloc),
        tostring(it.level), it.containerId and string.format("%.0f", it.containerId) or "-",
        it.onKeyring and "k" or "-")
    end
  end
  table.sort(parts)
  return "L" .. tostring(self.charLevel) .. "|" .. table.concat(parts, ";")
end

function Model:changed(changeType, ids)
  self.generation = self.generation + 1
  local sig = self:gearSignature()
  local gear = sig ~= self.gearSig
  if gear then
    self.gearSig = sig
    self.gearGeneration = self.gearGeneration + 1
  end
  local info = { generation = self.generation, gearGeneration = self.gearGeneration, gear = gear }
  for _, fn in ipairs(self.listeners) do
    pcall(fn, changeType, ids or {}, info)
  end
  return gear
end

-- Returns an unsubscribe function.
function Model:onChange(fn)
  if type(fn) ~= "function" then return function() end end
  self.listeners[#self.listeners + 1] = fn
  return function()
    for i, f in ipairs(self.listeners) do
      if f == fn then table.remove(self.listeners, i) return end
    end
  end
end

function Model:setUncertain(why)
  self.uncertain = true
  self.uncertainWhy = why
end

---------------------------------------------------------------------------
-- Queries

function Model:get(id) return self.items[id] end

function Model:isSeeded() return self.seededAt ~= nil end

local function sorted(list)
  table.sort(list, function(a, b) return (a.seq or 0) < (b.seq or 0) end)
  return list
end

function Model:select(pred)
  local out = {}
  for _, it in pairs(self.items) do
    if pred(it) then out[#out + 1] = it end
  end
  return sorted(out)
end

function Model:carried() return self:select(function(it) return M.location(it) == "carried" end) end
function Model:worn() return self:select(function(it) return M.location(it) == "worn" end) end
function Model:keyring() return self:select(function(it) return it.onKeyring end) end
function Model:contents(bagId)
  return self:select(function(it) return it.containerId ~= nil and it.containerId == bagId end)
end
function Model:dirtyItems() return self:select(function(it) return it.dirty end) end

function Model:counts()
  local c = { carried = 0, worn = 0, inBags = 0, keys = 0, total = 0, dirty = 0, bags = 0 }
  for _, it in pairs(self.items) do
    local loc = M.location(it)
    c.total = c.total + 1
    if loc == "carried" then c.carried = c.carried + 1
    elseif loc == "worn" then c.worn = c.worn + 1
    elseif loc == "bag" then c.inBags = c.inBags + 1
    else c.keys = c.keys + 1 end
    if it.dirty then c.dirty = c.dirty + 1 end
    if it.type == itemdata.CONTAINER and loc == "carried" then c.bags = c.bags + 1 end
  end
  return c
end

-- Seconds left on an item's timer at clock time `now` (nil: no timer).
function Model:timeLeft(it, now)
  if not it or not it.timerAt then return nil end
  local left = it.timerAt - (now or self.clock())
  if left < 0 then left = 0 end
  return left
end

---------------------------------------------------------------------------
-- Changes. Each public method is one change (one generation step) unless it
-- changed nothing.

local function sameFields(a, b)
  return a.flagString == b.flagString and a.rawName == b.rawName and a.level == b.level
    and a.type == b.type and a.unique == b.unique and a.wearloc == b.wearloc
    and a.timerAt == b.timerAt and a.containerId == b.containerId
    and a.onKeyring == b.onKeyring and a.dirty == b.dirty
end

-- Insert or update from a data row. loc: nil keeps an existing item's
-- location (a new item goes to the top level); a table sets it.
-- Returns "added" | "updated" | "same".
function Model:upsertRow(row, source, loc, opts)
  opts = opts or {}
  local now = self.clock()
  local old = self.items[row.id]
  local useLoc = loc
  if not useLoc then
    useLoc = old and { containerId = old.containerId, onKeyring = old.onKeyring } or {}
  end
  local it = self:fromRow(row, source, useLoc, now)
  if old then
    it.seq = old.seq
    -- {invitem} names carry no color codes: keep the colored name we have
    -- when the clean text is the same.
    if old.rawName and old.name == it.name and it.rawName == it.name then
      it.rawName = old.rawName
    end
    -- A timer read again within the tolerance keeps its first expiry.
    if old.timerAt and it.timerAt and math.abs(old.timerAt - it.timerAt) <= self.timerTolerance then
      it.timerAt = old.timerAt
    end
    if sameFields(old, it) then
      old.source, old.updatedAt = source, now
      return "same"
    end
  else
    it.seq = self:nextSeqNo()
  end
  self.items[row.id] = it
  if not opts.silent then self:changed(old and "update" or "add", { row.id }) end
  return old and "updated" or "added"
end

-- A placeholder for an id an event named but the model does not know.
function Model:stub(id, loc)
  local now = self.clock()
  local it = {
    id = id, flags = {}, flagString = "", rawName = "", name = "?",
    level = nil, type = nil, typeName = "?", unique = nil, wearloc = (loc and loc.wearloc) or -1,
    timerAt = nil, containerId = loc and loc.containerId, onKeyring = (loc and loc.onKeyring) or false,
    source = "event", dirty = true, updatedAt = now, seq = self:nextSeqNo(),
  }
  self.items[id] = it
  self:changed("add", { id })
  return it
end

-- Remove an item, and the contents of a container. Returns the removed ids.
function Model:remove(id, opts)
  if not self.items[id] then return {} end
  local ids = { id }
  self.items[id] = nil
  for cid, it in pairs(self.items) do
    if it.containerId == id then
      self.items[cid] = nil
      ids[#ids + 1] = cid
    end
  end
  if not (opts and opts.silent) then self:changed("remove", ids) end
  return ids
end

-- Move to a location: { containerId = id } (a bag), { onKeyring = true },
-- or {} (top level). Flags are never touched (confirmed in the game: a kept
-- item keeps K in and out of a bag). Also leaves `dirty` alone.
function Model:move(id, loc)
  local it = self.items[id]
  if not it then return false end
  local cid = loc.containerId
  local kr = loc.onKeyring and true or false
  if it.containerId == cid and it.onKeyring == kr and (it.wearloc == -1 or it.wearloc == nil) then
    return false
  end
  it.containerId, it.onKeyring, it.wearloc = cid, kr, -1
  it.updatedAt = self.clock()
  self:changed("move", { id })
  return true
end

function Model:setWearloc(id, wearloc)
  local it = self.items[id]
  if not it then return false end
  if it.wearloc == wearloc and it.containerId == nil and not it.onKeyring then return false end
  it.wearloc, it.containerId, it.onKeyring = wearloc, nil, false
  it.updatedAt = self.clock()
  self:changed(wearloc == -1 and "unwear" or "wear", { id })
  return true
end

function Model:markDirty(id)
  local it = self.items[id]
  if not it or it.dirty then return false end
  it.dirty = true
  self.needsRefresh = true
  self:changed("dirty", { id })
  return true
end

function Model:setCharLevel(level)
  level = tonumber(level)
  if not level or level == self.charLevel then return false end
  self.charLevel = level
  self:changed("level", {})
  return true
end

-- Remember an item put into the vault (action 9) and remove it.
function Model:toVault(id)
  local it = self.items[id]
  if not it then return {} end
  self.vault[id] = copyItem(it)
  return self:remove(id)
end

---------------------------------------------------------------------------
-- Snapshots

-- Replace everything with a full scan, atomically (one change).
-- snapshot = { inventory = rows, worn = rows, keys = rows,
--              containers = { [bagId] = rows } }   (rows: itemdata.parseLine)
function Model:replace(snapshot)
  local now = self.clock()
  local old = self.items
  local items = {}
  local function put(row, source, loc)
    local it = self:fromRow(row, source, loc, now)
    local prev = old[row.id]
    it.seq = prev and prev.seq or self:nextSeqNo()
    items[row.id] = it
  end
  for _, row in ipairs(snapshot.inventory or {}) do put(row, "invdata", {}) end
  for _, row in ipairs(snapshot.worn or {}) do put(row, "eqdata", {}) end
  for _, row in ipairs(snapshot.keys or {}) do put(row, "keyring", { onKeyring = true }) end
  for bagId, rows in pairs(snapshot.containers or {}) do
    for _, row in ipairs(rows) do put(row, "invdata", { containerId = bagId }) end
  end
  self.items = items
  self.seededAt, self.verifiedAt = now, now
  self.uncertain, self.uncertainWhy, self.needsRefresh = false, nil, false
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  self:changed("replace", ids)
end

local SCOPES = {
  carried = function(it) return M.location(it) == "carried" end,
  worn = function(it) return M.location(it) == "worn" end,
  keyring = function(it) return it.onKeyring end,
}

local function scopePred(scope)
  if type(scope) == "table" and scope.bag then
    return function(it) return it.containerId == scope.bag end
  end
  return assert(SCOPES[scope], "unknown scope " .. tostring(scope))
end

local function scopeLoc(scope)
  if type(scope) == "table" and scope.bag then return { containerId = scope.bag } end
  if scope == "keyring" then return { onKeyring = true } end
  return {}
end

local function normFlags(s)
  local t = {}
  for c in string.gmatch(s or "", "%a") do t[#t + 1] = c end
  table.sort(t)
  return table.concat(t)
end

-- Compare a fresh read of one scope with the model, without changing it.
-- scope: "carried" (invdata), "worn" (eqdata), "keyring" (keyring data) or
-- { bag = id } (invdata <id>).
-- Returns { ok, added = {row...}, removed = {item...},
--           changed = { { id, name, fields = { "flags", ... }, before, after, dirty } } }
-- An entry is `expected` when the model item was dirty (a known gap).
function Model:diff(rows, scope)
  scope = scope or "carried"
  local pred = scopePred(scope)
  local loc = scopeLoc(scope)
  local now = self.clock()
  local report = { added = {}, removed = {}, changed = {} }
  local fresh = {}
  for _, row in ipairs(rows or {}) do fresh[row.id] = row end
  for _, row in ipairs(rows or {}) do
    local it = self.items[row.id]
    if not it then
      report.added[#report.added + 1] = row
    else
      local fields = {}
      if not pred(it) then fields[#fields + 1] = "location" end
      if normFlags(it.flagString) ~= normFlags(row.flagString) then fields[#fields + 1] = "flags" end
      if it.name ~= row.name then fields[#fields + 1] = "name" end
      if it.level ~= row.level then fields[#fields + 1] = "level" end
      if it.type ~= row.type then fields[#fields + 1] = "type" end
      if it.unique ~= row.unique then fields[#fields + 1] = "unique" end
      if it.wearloc ~= row.wearloc and scope ~= "carried" then fields[#fields + 1] = "wearloc" end
      local freshAt = (row.timer and row.timer >= 0) and (now + row.timer) or nil
      if (it.timerAt == nil) ~= (freshAt == nil)
        or (freshAt and math.abs(it.timerAt - freshAt) > self.timerTolerance) then
        fields[#fields + 1] = "timer"
      end
      if #fields > 0 then
        report.changed[#report.changed + 1] = { id = row.id, name = row.name, fields = fields,
          before = copyItem(it), after = row, expected = it.dirty or nil }
      end
    end
  end
  for _, it in ipairs(self:select(pred)) do
    if not fresh[it.id] then
      report.removed[#report.removed + 1] = copyItem(it)
      if it.dirty then report.removed[#report.removed].expected = true end
    end
  end
  report.ok = M.unexpected(report) == 0
  report.loc = loc
  return report
end

-- Number of diff entries that are not explained by a dirty item.
function M.unexpected(report)
  local n = #(report.added or {})
  for _, e in ipairs(report.removed or {}) do if not e.expected then n = n + 1 end end
  for _, e in ipairs(report.changed or {}) do if not e.expected then n = n + 1 end end
  return n
end

-- Apply a fresh read of one scope: items of the scope that are not in it are
-- removed (with their contents), every row is upserted into the scope.
-- One change. Returns the diff (computed before applying).
function Model:applyScope(rows, scope, source)
  local report = self:diff(rows, scope)
  local pred = scopePred(scope)
  local loc = report.loc
  local now = self.clock()
  local touched = {}
  local fresh = {}
  for _, row in ipairs(rows or {}) do fresh[row.id] = true end
  for _, it in ipairs(self:select(pred)) do
    if not fresh[it.id] then
      for _, id in ipairs(self:remove(it.id, { silent = true })) do touched[#touched + 1] = id end
    end
  end
  for _, row in ipairs(rows or {}) do
    local r = self:upsertRow(row, source, loc, { silent = true })
    if r ~= "same" then touched[#touched + 1] = row.id end
  end
  if scope == "carried" then self.verifiedAt = now end
  if #self:dirtyItems() == 0 then self.needsRefresh = false end
  if #touched > 0 then self:changed("scope", touched) end
  return report
end

return M
