-- aard.invmon: parse {invmon} / {invitem} tags and apply them to the model.
-- Pure Lua 5.1, no Mudlet APIs (timers are injected).
--
-- Tags (help invmon; fixtures/invmon_01_put_get_keep_wear.txt):
--   {invmon}action,objectid,containerid,wear-loc
--   {invitem}<invdata row>   the item's full row (names without color codes)
-- The order of a tag and its message line varies (before the message for
-- put/get/remove, after it for wear), so tags are handled on their own,
-- never tied to message lines.
--
--   invmon.parse(line) -> list of
--     { kind = "invmon", action, id, containerId, wearloc, text }
--     { kind = "invitem", row, text }
--     { kind = "malformed", tag = "invmon"|"invitem", text }
--   `text` is exactly the tag text found on the line (to cut it from screen).
--
--   local p = invmon.new{ model, clock, timer, cancelTimer, config,
--                         onRefresh = function(reason) end, log = aard.log }
--   p:apply(ev [, { replay = true }])   -> note (string) describing what happened
--   p.events                             last events (newest last)
--   p.pending                            id -> { kind = "row"|"confirm" }: the other
--                                        half of an add is awaited
--   p.applied                            number of tags applied
local util = require("aard.util")
local itemdata = require("aard.itemdata")
local modelmod = require("aard.model")

local M = {}

-- What each action code means (help invmon). Codes 1-7 and 9-12; 8 is not
-- documented.
M.ACTIONS = {
  [1] = "removed (was worn)",
  [2] = "worn",
  [3] = "removed from inventory",
  [4] = "added to inventory",
  [5] = "taken out of container",
  [6] = "put into container",
  [7] = "consumed",
  [9] = "put into vault",
  [10] = "removed from vault",
  [11] = "put into keyring",
  [12] = "taken from keyring",
}

-- Seen in a real capture (the rest are documented but synthetic in tests).
-- 3 and 7: fixtures/invmon_03 (drop, sell; eating, a potion). Not used by
-- any code: unverified-events.log still samples 3 and 7 (give, pills, ...).
M.OBSERVED = { [1] = true, [2] = true, [3] = true, [5] = true, [6] = true, [7] = true }

local INVMON = "{invmon}"
local INVITEM = "{invitem}"

function M.parse(line)
  local out = {}
  if type(line) ~= "string" then return out end
  line = string.gsub(line, "\r$", "")
  local pos = 1
  while true do
    local s = string.find(line, INVMON, pos, true)
    if not s then break end
    local a, id, c, w = string.match(line, "^{invmon}(%-?%d+),(%d+),(%-?%d+),(%-?%d+)", s)
    if a then
      local text = string.format("{invmon}%s,%s,%s,%s", a, id, c, w)
      out[#out + 1] = { kind = "invmon", action = tonumber(a), id = tonumber(id),
        containerId = tonumber(c), wearloc = tonumber(w), text = text }
      pos = s + #text
    else
      out[#out + 1] = { kind = "malformed", tag = "invmon", text = util.trim(string.sub(line, s)) }
      pos = s + #INVMON
    end
  end
  local s = string.find(line, INVITEM, 1, true)
  if s then
    local rest = string.gsub(string.sub(line, s + #INVITEM), "%s+$", "")
    local row = itemdata.parseLine(rest)
    if row then
      out[#out + 1] = { kind = "invitem", row = row, text = INVITEM .. rest }
    else
      out[#out + 1] = { kind = "malformed", tag = "invitem", text = INVITEM .. rest }
    end
  end
  return out
end

local P = {}
P.__index = P

function M.new(opts)
  local p = setmetatable({}, P)
  p.model = assert(opts.model, "invmon.new: model is required")
  p.clock = opts.clock or os.time
  p.timer = opts.timer
  p.cancelTimerFn = opts.cancelTimer
  p.config = opts.config or {}
  p.onRefresh = opts.onRefresh
  p.log = opts.log
  p.events = {}
  p.applied = 0
  p.pending = {}   -- id -> timer handle: waiting for an {invitem} row
  return p
end

function P:note(level, text)
  if self.log then self.log:add(level, text) end
end

function P:record(ev, note)
  local max = tonumber(self.config.eventsKept) or 100
  local e = { at = self.clock(), kind = ev.kind, action = ev.action, id = ev.id or (ev.row and ev.row.id),
    containerId = ev.containerId, wearloc = ev.wearloc, text = ev.text, note = note }
  local it = e.id and self.model:get(e.id)
  e.name = it and it.name or (ev.row and ev.row.name) or nil
  self.events[#self.events + 1] = e
  while #self.events > max do table.remove(self.events, 1) end
end

function P:recent(n)
  local out = {}
  for i = math.max(1, #self.events - n + 1), #self.events do out[#out + 1] = self.events[i] end
  return out
end

function P:requestRefresh(reason)
  self.model.needsRefresh = true
  if self.onRefresh then pcall(self.onRefresh, reason) end
end

-- The id is unknown: a dirty stub at `loc`, and ask for a refresh.
function P:unknown(id, loc, what)
  self.model:stub(id, loc)
  self.model.needsRefresh = true
  self:requestRefresh(what .. " for unknown id " .. util.idString(id))
  return "unknown id: stub created, refresh requested"
end

function P:cancelPending(id)
  local pe = self.pending[id]
  if pe == nil then return nil end
  self.pending[id] = nil
  if self.cancelTimerFn and pe.h ~= nil then pcall(self.cancelTimerFn, pe.h) end
  return pe.kind
end

-- Wait `invitemWaitSec` for the other half of an "added" pair; when it does
-- not come, the item is marked dirty and a refresh is requested.
function P:waitFor(id, kind, what)
  local m = self.model
  local wait = tonumber(self.config.invitemWaitSec) or 2
  local entry = { kind = kind }
  local function giveUp()
    if self.pending[id] ~= entry then return end
    self.pending[id] = nil
    if m:get(id) then
      m:markDirty(id)
      self:requestRefresh(what .. " for " .. util.idString(id))
      self:note("warn", what .. " for " .. util.idString(id) .. ": marked dirty")
    end
  end
  self.pending[id] = entry
  if self.timer and wait > 0 then
    entry.h = self.timer(wait, giveUp)
  else
    giveUp()
  end
end

-- Action 4/10 ("added"). Real loot (fixtures/invmon_02_loot_pickup.txt):
-- {invitem}<row> comes FIRST, then {invmon}4 confirms it. The other order
-- is handled too: the row is then awaited.
function P:added(id, vaultCopy)
  local m = self.model
  if self:cancelPending(id) == "confirm" and m:get(id) then
    m:move(id, {})
    return "confirmed (row already received)"
  end
  local it = m:get(id)
  if it then
    m:move(id, {})
  elseif vaultCopy then
    local c = modelmod.copyItem(vaultCopy)
    c.containerId, c.onKeyring, c.wearloc = nil, false, -1
    c.seq = m:nextSeqNo()
    m.items[id] = c
    m.vault[id] = nil
    m:changed("add", { id })
  else
    m:stub(id, {})
  end
  self:waitFor(id, "row", "no {invitem} row")
  return "waiting for {invitem}"
end

-- Apply one parsed tag. opts.replay: re-applying an event after a read job
-- (not recorded again, no waiting for rows). Never throws.
function P:apply(ev, opts)
  opts = opts or {}
  local ok, note = pcall(function() return self:applyRaw(ev, opts) end)
  if not ok then
    self.model:setUncertain("error applying " .. tostring(ev.text) .. ": " .. tostring(note))
    self:note("warn", "error applying " .. tostring(ev.text) .. ": " .. tostring(note))
    note = "error: " .. tostring(note)
  end
  if not opts.replay then
    self.applied = self.applied + 1
    self:record(ev, note)
  end
  return note
end

function P:applyRaw(ev, opts)
  local m = self.model
  if ev.kind == "malformed" then
    m:setUncertain("malformed tag: " .. tostring(ev.text))
    self:note("warn", "malformed tag: " .. tostring(ev.text))
    return "malformed: model marked uncertain"
  end
  if ev.kind == "invitem" then
    local id = ev.row.id
    local known = m:get(id) ~= nil
    local waited = self:cancelPending(id)
    local r = m:upsertRow(ev.row, "invitem", nil)
    if waited == "row" then return "row " .. r .. " (confirms the add)" end
    -- A row for an id we did not have: an add, to be confirmed by
    -- {invmon}4/10. A row for a known id is an update (keep/unkeep).
    if not known and not opts.replay then
      self:waitFor(id, "confirm", "no {invmon} add confirming the {invitem} row")
      return "row added, waiting for {invmon}4"
    end
    return "row " .. r
  end
  local a, id = ev.action, ev.id
  local it = m:get(id)
  if a == 1 then
    if not it then return self:unknown(id, { wearloc = -1 }, "remove") end
    m:setWearloc(id, -1)
    return "unworn"
  elseif a == 2 then
    if not it then return self:unknown(id, { wearloc = ev.wearloc }, "wear") end
    m:setWearloc(id, ev.wearloc)
    return "worn at " .. tostring(ev.wearloc)
  elseif a == 3 or a == 7 then
    self:cancelPending(id)
    if not it then return "unknown id: nothing to remove" end
    local ids = m:remove(id)
    return "removed" .. (#ids > 1 and (" with " .. (#ids - 1) .. " contained items") or "")
  elseif a == 4 or a == 10 then
    if opts.replay then
      if not it then m:stub(id, {}) return "stub (replay)" end
      m:move(id, {})
      return "top level (replay)"
    end
    return self:added(id, a == 10 and m.vault[id] or nil)
  elseif a == 5 then
    if not it then return self:unknown(id, {}, "get from container") end
    m:move(id, {})
    return "to top level"
  elseif a == 6 then
    if not it then return self:unknown(id, { containerId = ev.containerId }, "put into container") end
    if not m:get(ev.containerId) then
      self:note("debug", "container " .. util.idString(ev.containerId) .. " is not in the model")
    end
    m:move(id, { containerId = ev.containerId })
    return "into " .. util.idString(ev.containerId)
  elseif a == 9 then
    self:cancelPending(id)
    if not it then return "unknown id: nothing to remove" end
    m:toVault(id)
    return "to vault (remembered)"
  elseif a == 11 then
    if not it then return self:unknown(id, { onKeyring = true }, "put into keyring") end
    m:move(id, { onKeyring = true })
    return "onto keyring"
  elseif a == 12 then
    if not it then return self:unknown(id, {}, "get from keyring") end
    m:move(id, {})
    return "off keyring"
  end
  m:setUncertain("unknown invmon action " .. tostring(a) .. " in " .. tostring(ev.text))
  self:note("warn", "unknown invmon action " .. tostring(a) .. ": " .. tostring(ev.text))
  return "unknown action: model marked uncertain"
end

function P:shutdown()
  for id in pairs(self.pending) do self:cancelPending(id) end
end

-- One line for `aard events`.
function M.describe(e, now)
  local when = os.date("%H:%M:%S", math.floor(e.at or 0))
  local what
  if e.kind == "invmon" then
    what = string.format("%s %s", tostring(e.action), M.ACTIONS[e.action] or "UNKNOWN ACTION")
  elseif e.kind == "invitem" then
    what = "invitem row"
  else
    what = "malformed"
  end
  local id = e.id and util.idString(e.id) or ""
  local extra = ""
  if e.kind == "invmon" and (e.action == 5 or e.action == 6) then
    extra = " bag " .. util.idString(e.containerId)
  elseif e.kind == "invmon" and (e.action == 1 or e.action == 2) then
    extra = " wearloc " .. tostring(e.wearloc)
  end
  return string.format("%s  %-26s %s%s %s -> %s", when, what, id, extra,
    e.name and ("(" .. e.name .. ")") or "", tostring(e.note))
end

return M
