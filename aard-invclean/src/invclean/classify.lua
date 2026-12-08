-- invclean.classify: decide what a dry-run plan would do with one top-level
-- inventory item. Lua 5.1, no Mudlet APIs, no side effects.
--
--   classify.needsDetails(item, rules) -> true when `invdetails <id>` is worth sending
--   classify.classify(item, details, rules, ctx) -> { category, reason }
--
-- item    : an invdata row (invclean.itemdata)
-- details : the parsed invdetails for it (invclean.invdetails) or nil
-- rules   : invclean.rules table (invclean.rules.defaults() when nil)
-- ctx     : optional { needed = bool (default: needsDetails(item, rules)),
--                     refused = { ["<id>"] = true } shop-refused ids (Session 3) }
--
-- Order, first match wins:
--   1  flag K                                   -> KEPT
--   2  name in protectNames                     -> PROTECTED  "protectNames 'x'"
--   3  unique == 1, or details flag "held"      -> PROTECTED  "unique" / "held"
--   4  details.owner                            -> OWNED      (needs destroy)
--   5  type in protectedTypes                   -> PROTECTED  "type <name>"
--   *  needed details but have none             -> UNKNOWN    "no details"
--   *  id in ctx.refused (a shop said "not       -> DISPOSE    "shop refused"
--      interested"), unless a consumable type
--   6  name in sellNames / disposeNames         -> SELL / DISPOSE
--   7  type in consumableTypes                  -> CONSUMABLE (never sold or disposed)
--   8  details flag "nosell" / value 0          -> DISPOSE    "nosell" / "value 0"
--   9  type in gearTypes                        -> GEAR (gearPolicy "review")
--                                                  SELL (gearPolicy "sell")
--   10 type in sellTypes                        -> SELL
--   11 anything else                            -> REVIEW     (type name)
--
-- Two steps sit earlier than in the Session 2 brief, because its own
-- expected results need it (see CLAUDE.md "Classification order"):
--   * "no details" comes before the name rules and gear, so nothing is
--     planned for SELL, DISPOSE or GEAR without owner/held having been seen.
--   * nosell / value 0 comes before gear: the nosell training boots (Armor)
--     are DISPOSE, not GEAR. Consumables are checked before it: the nosell
--     Academy potions stay CONSUMABLE.
local itemdata = require("invclean.itemdata")
local rulesmod = require("invclean.rules")

local M = {}

M.CATEGORIES = { "SELL", "DISPOSE", "OWNED", "GEAR", "REVIEW", "UNKNOWN",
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

local function result(category, reason) return { category = category, reason = reason } end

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

  if ctx.refused and ctx.refused[string.format("%.0f", item.id or 0)]
    and not has(rules.consumableTypes, item.type) then
    return result("DISPOSE", "shop refused")
  end

  entry = rulesmod.matchName(item.name, rules.sellNames)
  if entry then return result("SELL", "sellNames '" .. entry .. "'") end
  entry = rulesmod.matchName(item.name, rules.disposeNames)
  if entry then return result("DISPOSE", "disposeNames '" .. entry .. "'") end

  if has(rules.consumableTypes, item.type) then
    return result("CONSUMABLE", "type " .. typeName(item))
  end

  if flag(details, "nosell") then return result("DISPOSE", "nosell") end
  if details and details.value == 0 then return result("DISPOSE", "value 0") end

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
