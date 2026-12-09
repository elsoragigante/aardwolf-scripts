-- aard.ic_classify (ported from aard-invclean 0.5.0, invclean.classify): decide which category one top-level inventory item is
-- in. Lua 5.1, no Mudlet APIs, no side effects.
--
--   classify.needsDetails(item, rules) -> true when `invdetails <id>` is worth sending
--   classify.classify(item, details, rules, ctx) -> verdict
--
-- item    : an invdata row (invclean.itemdata)
-- details : the parsed invdetails for it (invclean.invdetails) or nil
-- rules   : invclean.rules table (invclean.rules.defaults() when nil)
-- ctx     : optional { needed = bool (default: needsDetails(item, rules)),
--                     marks = { ["<id>"] = entry } (invclean.marks entries),
--                     candidates = { ["<id>"] = c } (invclean.gear info.byId:
--                       what aard-inveq calls an upgrade or empty-slot candidate) }
-- verdict : { category, reason, auto = true (automatic dispose mark),
--             manual = true (a stored user/refused-by mark), keeper, time }
--
-- Order, first match wins (0.4.0):
--   1  flag K                                   -> KEPT
--   2  name in protectNames                     -> PROTECTED  "protectNames 'x'"
--   3  unique == 1, or details flag "held"      -> PROTECTED  "unique" / "held"
--   4  details.owner                            -> OWNED      (destroy by hand; never acted on)
--   5  type in protectedTypes                   -> PROTECTED  "type <name>"
--   6  needed details but have none             -> UNKNOWN    "no details"
--   7  type in consumableTypes                  -> CONSUMABLE (never sold, marked or disposed)
--   8  a stored manual dispose mark             -> MARKED     "user" / "refused by <keeper>"
--   8b aard-inveq names the id (0.5.0)          -> GEAR-CANDIDATE "upgrade for body (+25)" /
--                                                  "fills empty second"
--   9  details flag "nosell"                    -> MARKED     "nosell"   (auto)
--   10 details value 0                          -> MARKED     "value 0"  (auto)
--   11 name in sellNames                        -> SELL       "sellNames 'x'"
--   12 name in disposeNames                     -> MARKED     "rule"     (auto)
--   13 a stored refusal                         -> REFUSED    "refused by <keeper>"
--   14 type in gearTypes                        -> GEAR (gearPolicy "review") / SELL ("sell")
--   15 type in sellTypes                        -> SELL
--   16 anything else                            -> REVIEW
-- Consumables come before every mark (the Academy potions carry nosell and
-- must stay CONSUMABLE); nosell / value 0 come before sellNames (such an item
-- can never be sold, so no sell attempt is planned).
-- GEAR-CANDIDATE (0.5.0) comes right after the manual mark: an explicit
-- "mark for disposal" still wins, but no automatic mark, name rule, refusal
-- or gearPolicy can turn an item inveq wants into something clean sells or
-- dispose takes. It does not depend on gearTypes: whatever inveq lists is
-- wearable gear.
local itemdata = require("aard.itemdata")
local rulesmod = require("aard.ic_rules")
local gear = require("aard.ic_gear")

local M = {}

M.CATEGORIES = { "SELL", "GEAR-CANDIDATE", "GEAR", "REVIEW", "REFUSED", "UNKNOWN", "MARKED", "OWNED",
  "CONSUMABLE", "PROTECTED", "KEPT" }

local function has(list, n)
  for _, v in ipairs(list or {}) do
    if v == n then return true end
  end
  return false
end

local function isKept(item) return item.flags ~= nil and item.flags.K == true end

local function flag(details, name)
  return details ~= nil and details.flagSet ~= nil and details.flagSet[name] == true
end

local function typeName(item)
  return item.typeName or itemdata.typeName(item.type)
end

function M.needsDetails(item, rules)
  rules = rules or rulesmod.defaults()
  if isKept(item) then return false end
  if rulesmod.matchName(item.name, rules.protectNames) then return false end
  if has(rules.protectedTypes, item.type) then return false end
  if has(rules.consumableTypes, item.type) then return false end
  return true
end

local function result(category, reason, extra)
  local v = { category = category, reason = reason }
  for k, x in pairs(extra or {}) do v[k] = x end
  return v
end

local function isManual(reason)
  return reason == "user" or (type(reason) == "string" and string.sub(reason, 1, 11) == "refused by ")
end

function M.classify(item, details, rules, ctx)
  rules = rules or rulesmod.defaults()
  ctx = ctx or {}
  local needed = ctx.needed
  if needed == nil then needed = M.needsDetails(item, rules) end

  if isKept(item) then return result("KEPT", "kept") end
  local entry = rulesmod.matchName(item.name, rules.protectNames)
  if entry then return result("PROTECTED", "protectNames '" .. entry .. "'") end
  if item.unique == 1 then return result("PROTECTED", "unique") end
  if flag(details, "held") then return result("PROTECTED", "held") end
  if details and details.owner then
    return result("OWNED", "owner " .. details.owner)
  end
  if has(rules.protectedTypes, item.type) then
    return result("PROTECTED", "type " .. typeName(item))
  end
  if needed and not details then return result("UNKNOWN", "no details") end
  if has(rules.consumableTypes, item.type) then
    return result("CONSUMABLE", "type " .. typeName(item))
  end

  local mark = ctx.marks and ctx.marks[string.format("%.0f", item.id or 0)]
  if mark and mark.kind == "dispose" and isManual(mark.reason) then
    return result("MARKED", mark.reason, { manual = true, keeper = mark.keeper, time = mark.time })
  end
  local cand = ctx.candidates and ctx.candidates[string.format("%.0f", item.id or 0)]
  if cand then
    return result("GEAR-CANDIDATE", gear.describe(cand), { candidate = cand })
  end
  if flag(details, "nosell") then return result("MARKED", "nosell", { auto = true }) end
  if details and details.value == 0 then return result("MARKED", "value 0", { auto = true }) end

  entry = rulesmod.matchName(item.name, rules.sellNames)
  if entry then return result("SELL", "sellNames '" .. entry .. "'") end
  entry = rulesmod.matchName(item.name, rules.disposeNames)
  if entry then return result("MARKED", "rule", { auto = true, rule = entry }) end

  if mark and mark.kind == "refused" then
    return result("REFUSED", mark.reason, { keeper = mark.keeper, time = mark.time })
  end
  if has(rules.gearTypes, item.type) then
    if rules.gearPolicy == "sell" then return result("SELL", "gearPolicy sell") end
    return result("GEAR", "type " .. typeName(item))
  end
  if has(rules.sellTypes, item.type) then
    return result("SELL", "sellTypes " .. typeName(item))
  end
  return result("REVIEW", typeName(item))
end

return M
