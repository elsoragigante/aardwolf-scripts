-- aard.eq_analyze (ported from aard-inveq 0.5.1, inveq.analyze): find upgrades and fillers for empty slots in a scan result.
-- Lua 5.1, no Mudlet APIs.
--
--   local a = analyze.analyze(scanResult, config)
--
-- scanResult is what inveq.scan passes to its onDone: wearable, eqdata,
-- invdata, slots (compared, in slot order) and compares (slot -> parsed).
-- config: minDiff, maxPerSlot, maxEmpty, ignoreSlots, ignoreEmptySlots,
-- secondNeedsNoShield (defaults from inveq.config for anything missing).
--
-- Returns:
--   upgrades  = { { slot, flag, paired, worn = {id, name, level, score},
--                   item = {id, name, level, score, ids, count}, gain }, ... }
--               in slot order, best gain first within a slot.
--   empties   = { { flag, slots = {"medal2", ...}, from = "medal1",
--                   status = "ok" | "none", candidates = { item, ... } }, ... }
--   unchecked = { { flag, slots = {"above"}, reason }, ... }
--   skipped   = { { slot = "second", reason = "shield" | "held" | "ignored" }, ... }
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
--   * Dual wield (0.5.1): the off-hand slot (a `wield` slot after the first,
--     `second` in the wearable table) is not suggested while a `shield`-flag
--     slot or a `hold`-flag slot is occupied: Aardwolf's `help dual wield`
--     says dual wielding removes held and shield items, `help shields` that
--     only guardians may wield a second weapon with a shield. It is skipped
--     with reason "shield" (unless secondNeedsNoShield) or "held". Not
--     checked: the off-hand weapon's weight (half of the main weapon or
--     less) and whether the dual wield skill is learned.
--   * Slots in ignoreEmptySlots are skipped with reason "ignored" (never
--     suggested, never unchecked).
--   * Exact duplicates (same full name, level and score) in one slot's list
--     are one entry: item.ids holds every object id (first one first),
--     item.count how many. This happens before the maxPerSlot / maxEmpty cut.
local slots = require("aard.eq_slots")
local defaults = require("aard.eq_defaults")

local M = {}

local function setting(config, key)
  local v = config and config[key]
  if v == nil then v = defaults[key] end
  return v
end

local function copyItem(x)
  return { id = x.id, name = x.name, level = x.level, score = x.score,
    ids = x.ids, count = x.count, warnings = x.warnings }
end

-- Full, color-stripped names by object id from eqdata and invdata (compare
-- cuts names at 30 characters).
function M.fullNames(scan)
  local names = {}
  for _, key in ipairs({ "eqdata", "invdata" }) do
    local t = scan and scan[key]
    for _, item in ipairs((t and t.items) or {}) do
      if item.name and item.name ~= "" then names[item.id] = item.name end
    end
  end
  return names
end

-- Merge exact duplicates in `list` (keeps the order of first appearance).
-- get(entry) returns the item table, which gets ids and count. `names` maps
-- id -> full name (optional). Entries are not copied: the first of each
-- group is changed and returned.
function M.collapse(list, names, get)
  get = get or function(x) return x end
  names = names or {}
  local out, byKey = {}, {}
  for _, entry in ipairs(list) do
    local item = get(entry)
    local key = table.concat({ tostring(names[item.id] or item.name),
      tostring(item.level), tostring(item.score) }, "\0")
    local first = byKey[key]
    if first then
      local fi = get(first)
      fi.ids[#fi.ids + 1] = item.id
      fi.count = fi.count + 1
    else
      item.ids = { item.id }
      item.count = 1
      byKey[key] = entry
      out[#out + 1] = entry
    end
  end
  return out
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

local function findUpgrades(scan, w, config, names)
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
        item = { id = b.item.id, name = b.item.name, level = b.item.level, score = b.item.score },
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
      list = M.collapse(list, names, function(u) return u.item end)
      for i = 1, math.min(#list, maxPerSlot) do out[#out + 1] = list[i] end
    end
  end
  return out
end

-- A list of strings as a set; anything else (a bad setting) -> {}.
local function stringSet(list)
  local set = {}
  if type(list) ~= "table" then return set end
  for _, v in ipairs(list) do
    if type(v) == "string" then set[v] = true end
  end
  return set
end

-- Off-hand slots: every `wield`-flag slot after the first (`second`).
function M.offhandSlots(w)
  local set = {}
  local list = (w.byFlag and w.byFlag.wield) or {}
  for i = 2, #list do set[list[i]] = true end
  return set
end

-- Why the off-hand cannot be used now: "shield", "held" or nil.
function M.offhandBlocked(w, occupied, config)
  local function any(flag)
    for _, s in ipairs((w.byFlag and w.byFlag[flag]) or {}) do
      if occupied[s] then return true end
    end
    return false
  end
  if not setting(config, "secondNeedsNoShield") and any("shield") then return "shield" end
  if any("hold") then return "held" end
  return nil
end

local function findEmpties(scan, w, config, names)
  local empties, unchecked, skipped = {}, {}, {}
  if not scan.eqdata then return empties, unchecked, skipped end
  local maxEmpty = setting(config, "maxEmpty")
  local compares = scan.compares or {}
  local occupied = {}
  for _, item in ipairs(scan.eqdata.items or {}) do
    if item.slot then occupied[item.slot] = true end
  end

  local ignored = stringSet(setting(config, "ignoreEmptySlots"))
  local offhand = M.offhandSlots(w)
  local blocked = M.offhandBlocked(w, occupied, config)

  -- Empty slots grouped by wear flag, in slot order.
  local groups, byFlag = {}, {}
  for _, slot in ipairs(slots.emptySlots(w, scan.eqdata, setting(config, "ignoreSlots"))) do
    local flag = w.slots[slot].wearflag
    if ignored[slot] then
      skipped[#skipped + 1] = { slot = slot, reason = "ignored" }
      flag = nil
    elseif offhand[slot] and blocked then
      skipped[#skipped + 1] = { slot = slot, reason = blocked }
      flag = nil
    end
    if flag then
      local g = byFlag[flag]
      if not g then
        g = { flag = flag, slots = {} }
        byFlag[flag] = g
        groups[#groups + 1] = g
      end
      g.slots[#g.slots + 1] = slot
    end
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
        local list = {}
        for _, cand in ipairs(carried(c)) do
          list[#list + 1] = { id = cand.id, name = cand.name, level = cand.level, score = cand.score }
        end
        list = M.collapse(list, names)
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
  return empties, unchecked, skipped
end

function M.analyze(scan, config)
  local result = { upgrades = {}, empties = {}, unchecked = {}, skipped = {} }
  local w = scan and scan.wearable
  if not w then return result end
  local names = M.fullNames(scan)
  result.upgrades = findUpgrades(scan, w, config, names)
  result.empties, result.unchecked, result.skipped = findEmpties(scan, w, config, names)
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
