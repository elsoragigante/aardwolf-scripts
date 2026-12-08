-- inveq.analyze: find upgrades and fillers for empty slots in a scan result.
-- Lua 5.1, no Mudlet APIs.
--
--   local a = analyze.analyze(scanResult, config)
--
-- scanResult is what inveq.scan passes to its onDone: wearable, eqdata,
-- invdata, slots (compared, in slot order) and compares (slot -> parsed).
-- config: minDiff, maxPerSlot, maxEmpty, ignoreSlots (defaults from
-- inveq.config for anything missing).
--
-- Returns:
--   upgrades  = { { slot, flag, paired, worn = {id, name, level, score},
--                   item = {id, name, level, score}, gain }, ... }
--               in slot order, best gain first within a slot.
--   empties   = { { flag, slots = {"medal2", ...}, from = "medal1",
--                   status = "ok" | "none", candidates = { item, ... } }, ... }
--   unchecked = { { flag, slots = {"above"}, reason }, ... }
--
-- Rules:
--   * Only carried candidates count (wornInSlot == nil): a row labelled with
--     a slot is the item worn in the paired slot.
--   * A carried item that fits a paired flag appears in each slot's table. It
--     is reported once, against the slot with the lowest worn score (the
--     first in slot order on a tie), so the gain is the largest.
--   * An empty slot borrows the compare table of an occupied slot with the
--     same wear flag. If no slot with that flag is occupied (or its compare
--     failed), the empty slot is "unchecked": `eqcheck deep` looks it up.
local slots = require("inveq.slots")
local defaults = require("inveq.config")

local M = {}

local function setting(config, key)
  local v = config and config[key]
  if v == nil then v = defaults[key] end
  return v
end

local function copyItem(x)
  return { id = x.id, name = x.name, level = x.level, score = x.score }
end

-- Carried candidates of a compare result, best score first (ties keep the
-- game's order).
local function carried(c)
  local out = {}
  for i, cand in ipairs(c.candidates or {}) do
    if cand.wornInSlot == nil then
      out[#out + 1] = { item = cand, index = i }
    end
  end
  table.sort(out, function(a, b)
    if a.item.score ~= b.item.score then return a.item.score > b.item.score end
    return a.index < b.index
  end)
  for i = 1, #out do out[i] = out[i].item end
  return out
end

local function findUpgrades(scan, w, config)
  local minDiff = setting(config, "minDiff")
  local maxPerSlot = setting(config, "maxPerSlot")
  local compares = scan.compares or {}

  -- Each carried item against the slot with the lowest worn score.
  local best, ids = {}, {}
  for _, slot in ipairs(scan.slots or {}) do
    local c = compares[slot]
    if c and c.status == "ok" and c.worn then
      for _, cand in ipairs(carried(c)) do
        local b = best[cand.id]
        if not b then ids[#ids + 1] = cand.id end
        if not b or c.worn.score < b.worn.score then
          best[cand.id] = { slot = slot, worn = c.worn, item = cand }
        end
      end
    end
  end

  local perSlot = {}
  for _, id in ipairs(ids) do
    local b = best[id]
    local gain = b.item.score - b.worn.score
    if gain >= minDiff then
      local list = perSlot[b.slot] or {}
      perSlot[b.slot] = list
      local flag = w.slots[b.slot] and w.slots[b.slot].wearflag
      list[#list + 1] = {
        slot = b.slot,
        flag = flag,
        paired = flag ~= nil and #(w.byFlag[flag] or {}) > 1,
        worn = copyItem(b.worn),
        item = copyItem(b.item),
        gain = gain,
      }
    end
  end

  local out = {}
  for _, slot in ipairs(scan.slots or {}) do
    local list = perSlot[slot]
    if list then
      table.sort(list, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.item.id < b.item.id
      end)
      for i = 1, math.min(#list, maxPerSlot) do out[#out + 1] = list[i] end
    end
  end
  return out
end

local function findEmpties(scan, w, config)
  local empties, unchecked = {}, {}
  if not scan.eqdata then return empties, unchecked end
  local maxEmpty = setting(config, "maxEmpty")
  local compares = scan.compares or {}
  local occupied = {}
  for _, item in ipairs(scan.eqdata.items or {}) do
    if item.slot then occupied[item.slot] = true end
  end

  -- Empty slots grouped by wear flag, in slot order.
  local groups, byFlag = {}, {}
  for _, slot in ipairs(slots.emptySlots(w, scan.eqdata, setting(config, "ignoreSlots"))) do
    local flag = w.slots[slot].wearflag
    local g = byFlag[flag]
    if not g then
      g = { flag = flag, slots = {} }
      byFlag[flag] = g
      groups[#groups + 1] = g
    end
    g.slots[#g.slots + 1] = slot
  end

  for _, g in ipairs(groups) do
    local sibling, siblingFailed
    for _, s in ipairs(w.byFlag[g.flag] or {}) do
      if occupied[s] then
        local c = compares[s]
        if c and (c.status == "ok" or c.status == "none") then
          sibling = s
          break
        end
        siblingFailed = siblingFailed or s
      end
    end
    if sibling then
      local c = compares[sibling]
      local cands = {}
      if c.status == "ok" then
        local list = carried(c)
        for i = 1, math.min(#list, maxEmpty) do cands[i] = copyItem(list[i]) end
      end
      empties[#empties + 1] = {
        flag = g.flag, slots = g.slots, from = sibling,
        status = (#cands > 0) and "ok" or "none", candidates = cands,
      }
    else
      unchecked[#unchecked + 1] = {
        flag = g.flag, slots = g.slots,
        reason = siblingFailed and ("compare " .. siblingFailed .. " failed")
          or "nothing worn with this wear flag",
      }
    end
  end
  return empties, unchecked
end

function M.analyze(scan, config)
  local result = { upgrades = {}, empties = {}, unchecked = {} }
  local w = scan and scan.wearable
  if not w then return result end
  result.upgrades = findUpgrades(scan, w, config)
  result.empties, result.unchecked = findEmpties(scan, w, config)
  return result
end

-- Every slot keyword in the unchecked entries, in order.
function M.uncheckedSlots(analysis)
  local out = {}
  for _, u in ipairs(analysis.unchecked or {}) do
    for _, s in ipairs(u.slots) do out[#out + 1] = s end
  end
  return out
end

return M
