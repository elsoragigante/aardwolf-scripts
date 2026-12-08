-- invclean.actions: the safety core of Session 3. Lua 5.1, no Mudlet APIs,
-- no side effects. Everything that decides whether a mutating command may be
-- sent lives here, so it is tested outside Mudlet.
--
-- Command forms (the ONLY strings this package may ever send):
--   read-only : invdata | invdata <id> | keyring data | invdetails <id>
--   mutating  : sell <id> | keep <id> | drop <id> | sacrifice <id>
-- <id> is a full object id, digits only (`help objectid`: ids are exact and
-- cannot be shortened; `all.<id>` and `2.<id>` do not work). Never keywords,
-- never `all`, never destroy / unkeep / get / put / give / confirm.
--
--   actions.build(kind, id)        -> "sell 4001833296" | nil, why
--                                     THE only way a mutating command is made
--   actions.isMutating(cmd)        -> true for the four mutating forms
--   actions.isAllowed(cmd)         -> true for the eight forms above
--   actions.idString(id)           -> "4001833296" | nil
--   actions.check(kind, item, details, verdict)
--                                  -> true | false, why   (kind: keep/sell/dispose)
--   actions.allowedSet(item, details, verdict) -> { keep=, sell=, dispose= }
--   actions.revalidate(kind, target, scan, ctx)
--                                  -> { item, details, verdict } | nil, why
--   actions.judge(cmdKind, item, lines) -> { outcome = "ok"|"refused"|"unknown", ... }
--   actions.prepare(kind, scan, ctx, now)       -> pending | nil, why
--   actions.checkPending(pending, scan, ctx, now) -> true | false, reasons
--
-- ctx = { rules, lookup = function(item) -> cached details or nil,
--         refused = { ["<id>"] = true, ... } (shop-refused ids) }
local classify = require("invclean.classify")
local messages = require("invclean.messages")
local scan = require("invclean.scan")
local util = require("invclean.util")

local M = {}

M.MUTATING = { sell = true, keep = true, drop = true, sacrifice = true }
M.ACTIONS = { keep = true, sell = true, dispose = true }   -- what a user asks for
M.EXPIRY = 60   -- seconds a prepared batch stays confirmable

---------------------------------------------------------------------------
-- Command builder and allowlist.

-- The decimal form of an object id, or nil. Numbers must be positive
-- integers (ids exceed 2^31: "%.0f", never "%d"); strings must be digits only.
function M.idString(id)
  if type(id) == "number" then
    if id ~= id or id < 1 or id ~= math.floor(id) or id >= 1e15 then return nil end
    id = string.format("%.0f", id)
  end
  if type(id) ~= "string" or #id > 15 or not string.find(id, "^%d+$") then return nil end
  return id
end

function M.isMutating(cmd)
  if type(cmd) ~= "string" then return false end
  local kind, id = string.match(cmd, "^(%l+) (%d+)$")
  return kind ~= nil and M.MUTATING[kind] == true and #id <= 15
end

function M.isAllowed(cmd)
  return scan.isAllowed(cmd) or M.isMutating(cmd)
end

function M.build(kind, id)
  if type(kind) ~= "string" or not M.MUTATING[kind] then
    return nil, "not an allowed action: " .. tostring(kind)
  end
  local s = M.idString(id)
  if not s then return nil, "not an object id: " .. tostring(id) end
  local cmd = kind .. " " .. s
  if not M.isMutating(cmd) then return nil, "refused: " .. cmd end
  return cmd
end

---------------------------------------------------------------------------
-- What each action may touch.

local function isKept(item) return item.flags ~= nil and item.flags.K == true end
local function flag(details, name)
  return details ~= nil and details.flagSet ~= nil and details.flagSet[name] == true
end

-- kind: "keep", "sell" or "dispose" (drop + sacrifice).
--   keep    : not kept, not in a bag, not OWNED
--   sell    : SELL / GEAR / REVIEW with details; not nosell, value > 0
--   dispose : DISPOSE, or GEAR / REVIEW that are nosell or value 0; details
-- Never: KEPT, OWNED, items in bags; sell/dispose also never PROTECTED,
-- CONSUMABLE, UNKNOWN, unique, held, or anything with an owner.
function M.check(kind, item, details, verdict)
  if not M.ACTIONS[kind] then return false, "unknown action" end
  if type(item) ~= "table" then return false, "not in the inventory" end
  if item.containerId ~= nil then return false, "inside a bag" end
  local cat = verdict and verdict.category
  if cat == "OWNED" or (details and details.owner) then
    return false, "owned (destroy it by hand; never touched by invclean)"
  end
  if isKept(item) or cat == "KEPT" then return false, "kept" end
  if kind == "keep" then return true end

  if cat == "PROTECTED" or cat == "CONSUMABLE" or cat == "UNKNOWN" then
    return false, string.lower(tostring(cat))
  end
  if not details then return false, "no details (run invclean plan first)" end
  if item.unique == 1 then return false, "unique" end
  if flag(details, "held") then return false, "held" end
  local nosell = flag(details, "nosell")
  local value = tonumber(details.value)
  local worthless = value == 0
  if kind == "sell" then
    if cat ~= "SELL" and cat ~= "GEAR" and cat ~= "REVIEW" then
      return false, "category " .. tostring(cat)
    end
    if nosell then return false, "nosell (dispose instead)" end
    if value == nil then return false, "no value" end
    if worthless then return false, "value 0 (dispose instead)" end
    return true
  end
  -- dispose
  if cat == "DISPOSE" then return true end
  if (cat == "GEAR" or cat == "REVIEW") and (nosell or worthless) then return true end
  return false, "category " .. tostring(cat)
end

function M.allowedSet(item, details, verdict)
  return {
    keep = (M.check("keep", item, details, verdict)),
    sell = (M.check("sell", item, details, verdict)),
    dispose = (M.check("dispose", item, details, verdict)),
  }
end

-- The classification of a fresh row with the current rules, cache and
-- shop-refused list.
function M.verdict(item, details, ctx)
  ctx = ctx or {}
  return classify.classify(item, details, ctx.rules, { refused = ctx.refused })
end

-- The snapshot of a row a plan or batch remembers.
function M.snapshot(item, extra)
  local t = { id = item.id, name = item.name, level = item.level, type = item.type }
  for k, v in pairs(extra or {}) do t[k] = v end
  return t
end

local function findRow(list, idstr)
  for _, item in ipairs(list or {}) do
    if M.idString(item.id) == idstr then return item end
  end
  return nil
end

-- Check one target against a fresh scan, now. target = { id, name, level,
-- type } (a snapshot; name/level/type may be nil for a typed `keep <id>`).
function M.revalidate(kind, target, freshScan, ctx)
  ctx = ctx or {}
  local idstr = target and M.idString(target.id)
  if not idstr then return nil, "not an object id" end
  if not freshScan or not freshScan.inventory then return nil, "no fresh inventory" end
  local row = findRow(freshScan.inventory, idstr)
  if not row then
    for _, c in ipairs(freshScan.containers or {}) do
      if findRow(c.items, idstr) then return nil, "now inside a bag" end
    end
    return nil, "no longer in the inventory"
  end
  if target.name ~= nil and row.name ~= target.name then return nil, "name changed" end
  if target.level ~= nil and row.level ~= target.level then return nil, "level changed" end
  if target.type ~= nil and row.type ~= target.type then return nil, "type changed" end
  local details = ctx.lookup and ctx.lookup(row) or nil
  local verdict = M.verdict(row, details, ctx)
  local ok, why = M.check(kind, row, details, verdict)
  if not ok then return nil, why .. " (" .. verdict.category .. ")" end
  return { item = row, details = details, verdict = verdict }
end

---------------------------------------------------------------------------
-- Replies.

-- Lines after a single `keep` (fixture 06). Accepted only for keep.
M.KEEP_NOTE = {
  ["**NOTE: This is NOT the same as a 'keepflag' which is a trivia point"] = true,
  ["option that makes an item not count towards your item limit."] = true,
}

-- Judge the reply lines of one command for `item` (prompts removed, blank
-- lines dropped). Exactly one expected line for this item, and nothing else
-- (keep: its NOTE paragraph too). Anything else is "unknown".
--   sell      : "You sell <name> to <keeper> for N gold."   -> ok, gold
--               "<keeper> is not interested in <name>."      -> refused
--   keep      : "Keep status added to <name>."               -> ok
--   drop      : "You drop <name>."                           -> ok
--   sacrifice : "<god> is not impressed with <name>."        -> ok
--               "<god> gives you N gold coins for <name>."   -> ok, gold (fixtures 12/13)
--               "<name> crumbles into dust."                 -> ok, crumbled: the drop
--                 destroyed it; this line arrives after "You drop" (fixture 12),
--                 i.e. after the sacrifice was already sent
function M.judge(cmdKind, item, lines)
  local hit, extra = nil, {}
  for _, raw in ipairs(lines or {}) do
    local l = util.trim(raw)
    if l ~= "" then
      if cmdKind == "keep" and M.KEEP_NOTE[l] then
        -- the keepflag note
      else
        local m = messages.parse(l)
        local mine = m and m.name == item.name and (m.count == nil or m.count == 1)
        local expected = mine and (
          (cmdKind == "sell" and (m.kind == "sold" or m.kind == "notInterested"))
          or (cmdKind == "keep" and m.kind == "keep")
          or (cmdKind == "drop" and m.kind == "drop")
          or (cmdKind == "sacrifice" and (m.kind == "notImpressed" or m.kind == "sacrificed"
            or m.kind == "crumbled")))
        if expected and not hit then hit = m else extra[#extra + 1] = l end
      end
    end
  end
  if not hit or #extra > 0 then
    return { outcome = "unknown", lines = lines or {} }
  end
  if hit.kind == "notInterested" then
    return { outcome = "refused", keeper = hit.keeper, message = hit }
  end
  return { outcome = "ok", gold = hit.gold, keeper = hit.keeper, god = hit.god, message = hit,
    crumbled = hit.kind == "crumbled" or nil }
end

---------------------------------------------------------------------------
-- Batches.

M.BATCH_CATEGORY = { sell = "SELL", dispose = "DISPOSE" }

-- The items a batch would act on: every top-level item of the batch's
-- category that passes check() now.
function M.eligible(kind, freshScan, ctx)
  local out = {}
  local cat = M.BATCH_CATEGORY[kind]
  if not cat then return out end
  for _, item in ipairs(freshScan and freshScan.inventory or {}) do
    local details = ctx.lookup and ctx.lookup(item) or nil
    local verdict = M.verdict(item, details, ctx)
    if verdict.category == cat and M.check(kind, item, details, verdict) then
      out[#out + 1] = M.snapshot(item, { value = details and details.value })
    end
  end
  return out
end

function M.prepare(kind, freshScan, ctx, now)
  if not M.BATCH_CATEGORY[kind] then return nil, "unknown batch " .. tostring(kind) end
  local targets = M.eligible(kind, freshScan, ctx)
  if #targets == 0 then return nil, "nothing eligible to " .. kind end
  local total = 0
  for _, t in ipairs(targets) do total = total + (tonumber(t.value) or 0) end
  return { kind = kind, created = now, targets = targets, total = total }
end

-- Whether a pending batch may still run: not expired, and every target
-- passes revalidate() against `freshScan` (when given). reasons: list.
function M.checkPending(pending, freshScan, ctx, now)
  if not pending then return false, { "nothing pending" } end
  if now and pending.created and now - pending.created > M.EXPIRY then
    return false, { "expired (" .. M.EXPIRY .. " s)" }
  end
  if not freshScan then return true, {} end
  local reasons = {}
  for _, t in ipairs(pending.targets) do
    local ok, why = M.revalidate(pending.kind, t, freshScan, ctx)
    if not ok then
      reasons[#reasons + 1] = string.format("%s (id %s): %s", t.name, M.idString(t.id), why)
    end
  end
  return #reasons == 0, reasons
end

---------------------------------------------------------------------------
-- Console text (invclean.report segment style).

local function seg(text, color, link, hint)
  return { text = text, color = color, link = link, hint = hint }
end

function M.confirmLines(pending)
  local lines = {}
  local function add(l) lines[#lines + 1] = l end
  local n = #pending.targets
  local verb = pending.kind == "sell" and "sell" or "dispose of (drop, then sacrifice)"
  add({ seg(string.format("invclean %s: %d item%s would be sent, one command per object id:",
    pending.kind, n, n == 1 and "" or "s"), "white") })
  for _, t in ipairs(pending.targets) do
    local l = { seg("  " .. t.name, "green"), seg("  lvl " .. tostring(t.level), "grey"),
      seg("  id " .. M.idString(t.id), "grey") }
    if pending.kind == "sell" then
      l[#l + 1] = seg("  list value " .. tostring(t.value or "?"), "yellow")
    end
    add(l)
  end
  add({ seg(string.format("Count: %d. This will %s exactly these items.", n, verb), "white") })
  if pending.kind == "sell" then
    add({ seg(string.format("Total list value: %d gold (from invdetails; NOT the shop price, shops pay less).",
      pending.total), "yellow") })
  end
  add({ seg("Items are checked again against a fresh invdata before anything is sent.", "grey") })
  add({ seg("[confirm]", "cyan", { confirm = true }, "send these " .. n .. " " .. pending.kind .. " commands"),
    seg("  "), seg("[cancel]", "cyan", { cancel = true }, "forget this batch"),
    seg("   or type: invclean confirm / invclean cancel (expires in " .. M.EXPIRY .. " s)", "grey") })
  return lines
end

return M
