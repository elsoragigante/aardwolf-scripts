-- aard.ic_actions (ported from aard-invclean 0.5.0, invclean.actions): the safety core of Session 3. Lua 5.1, no Mudlet APIs,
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
--   actions.check(kind, item, details, verdict, opts)
--                                  -> true | false, why
--        opts.sellCandidates: sell may take GEAR-CANDIDATE (only a clean
--        batch with cleanSkipCandidates = false sets it)
--        kind: keep / sell / dispose (game commands) or mark / unmark (local)
--   actions.allowedSet(item, details, verdict) -> { keep=, sell=, dispose=, mark=, unmark= }
--   actions.revalidate(kind, target, scan, ctx)
--                                  -> { item, details, verdict } | nil, why
--   actions.judge(cmdKind, item, lines) -> { outcome = "ok"|"refused"|"unknown", ... }
--   actions.candidates(batch, scan, ctx, opts) -> targets, excluded
--        excluded = { candidates = { snapshot, ... }, level = { snapshot, ... } }
--   actions.prepare(batch, scan, ctx, now, opts) -> pending | nil, why
--        batch: "clean" (sell), "dispose" (drop + sacrifice), "markall" (local)
--   actions.checkPending(pending, scan, ctx, now) -> true | false, reasons
--
-- ctx  = { rules, lookup = function(item) -> cached details or nil,
--          marks = { ["<id>"] = entry } (invclean.marks),
--          candidates = { ["<id>"] = c } (invclean.gear; aard-inveq's list),
--          excluded = { ["<id>"] = why } (a clean batch's exclusions: never sold),
--          sellCandidates = bool }
-- opts = { cleanGear = bool, cleanReview = bool, level = character level,
--          cleanSkipCandidates = bool (default true), gearLevelMargin = n,
--          inveq = invclean.gear info or nil (shown on the confirmation screen) }
local classify = require("aard.ic_classify")
local messages = require("aard.ic_messages")
local scan = require("aard.ic_scan")
local sender = require("aard.sender")
local util = require("aard.ic_util")

local M = {}

M.MUTATING = { sell = true, keep = true, drop = true, sacrifice = true }
-- What a user can ask for. keep/sell/dispose send game commands (through
-- the executor); mark/unmark only change marks.lua.
M.ACTIONS = { keep = true, sell = true, dispose = true, mark = true, unmark = true }
M.LOCAL = { mark = true, unmark = true }
M.SENDS = { keep = true, sell = true, dispose = true }   -- the executor runs only these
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
  -- Session C: the text is built by aard.sender (the one place command
  -- text is made); the checks above and below are aard-invclean's.
  local cmd = sender.actionCommand(kind, s)
  if not cmd or not M.isMutating(cmd) then return nil, "refused: " .. kind .. " " .. s end
  return cmd
end


---------------------------------------------------------------------------
-- What each action may touch.

local function isKept(item) return item.flags ~= nil and item.flags.K == true end
local function flag(details, name)
  return details ~= nil and details.flagSet ~= nil and details.flagSet[name] == true
end

local SELLABLE = { SELL = true, GEAR = true, REVIEW = true, REFUSED = true }

-- kind:
--   keep    : any top-level item that is not kept and not OWNED
--   sell    : SELL / GEAR / REVIEW / REFUSED with details; never nosell or value 0;
--             GEAR-CANDIDATE only with opts.sellCandidates
--   dispose : MARKED (manual or automatic mark) with details
--   mark    : SELL / GEAR / REVIEW / REFUSED / GEAR-CANDIDATE with details (an
--             explicit user action, so an inveq candidate may be marked)
--   unmark  : MARKED by a manual mark ("user" / "refused by ..."); automatic
--             marks (nosell, value 0, rule) cannot be undone, only kept
-- Never: KEPT, OWNED, items in bags; and except keep never PROTECTED,
-- CONSUMABLE, UNKNOWN, unique, held, or anything without details.
function M.check(kind, item, details, verdict, opts)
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

  if kind == "sell" then
    local candidate = cat == "GEAR-CANDIDATE" and opts ~= nil and opts.sellCandidates == true
    if not SELLABLE[cat] and not candidate then
      if cat == "GEAR-CANDIDATE" then return false, "aard-inveq says it may be an upgrade" end
      return false, "category " .. tostring(cat)
    end
    if nosell then return false, "nosell (marked for disposal instead)" end
    if value == nil then return false, "no value" end
    if value == 0 then return false, "value 0 (marked for disposal instead)" end
    return true
  elseif kind == "dispose" then
    if cat == "MARKED" then return true end
    return false, "not marked for disposal (" .. tostring(cat) .. ")"
  elseif kind == "mark" then
    if cat == "MARKED" then return false, "already marked" end
    if SELLABLE[cat] or cat == "GEAR-CANDIDATE" then return true end
    return false, "category " .. tostring(cat)
  else -- unmark
    if cat ~= "MARKED" then return false, "not marked" end
    if not verdict.manual then
      return false, "marked automatically (" .. tostring(verdict.reason)
        .. "): it cannot be sold; use keep to keep it"
    end
    return true
  end
end

function M.allowedSet(item, details, verdict)
  local out = {}
  for k in pairs(M.ACTIONS) do out[k] = (M.check(k, item, details, verdict)) end
  return out
end

-- The classification of a fresh row with the current rules, cache and marks.
function M.verdict(item, details, ctx)
  ctx = ctx or {}
  return classify.classify(item, details, ctx.rules, { marks = ctx.marks, candidates = ctx.candidates })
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
-- type } (a snapshot; name/level/type may be nil for a typed command).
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
  if kind == "sell" and ctx.excluded and ctx.excluded[idstr] then
    return nil, "excluded from this clean (" .. tostring(ctx.excluded[idstr]) .. ")"
  end
  local details = ctx.lookup and ctx.lookup(row) or nil
  local verdict = M.verdict(row, details, ctx)
  local ok, why = M.check(kind, row, details, verdict, { sellCandidates = ctx.sellCandidates })
  if not ok then return nil, why .. " (" .. verdict.category .. ")" end
  return { item = row, details = details, verdict = verdict }
end

-- The automatic dispose marks of a scan: { ["<id>"] = { item, reason } }.
function M.autoMarks(freshScan, ctx)
  local out = {}
  for _, item in ipairs(freshScan and freshScan.inventory or {}) do
    local details = ctx.lookup and ctx.lookup(item) or nil
    local v = M.verdict(item, details, ctx)
    if v.category == "MARKED" and v.auto then
      out[M.idString(item.id)] = { item = item, reason = v.reason }
    end
  end
  return out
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
-- Batches. Each batch has one action and the categories it takes:
--   clean   : sell    SELL, REFUSED, and GEAR / REVIEW when cleanGear / cleanReview
--   dispose : dispose MARKED
--   markall : mark    REFUSED (local: marking sends nothing)

M.BATCHES = {
  clean = { action = "sell" },
  dispose = { action = "dispose" },
  markall = { action = "mark" },
}

function M.batchCategories(batch, opts)
  opts = opts or {}
  if batch == "clean" then
    return { SELL = true, REFUSED = true, GEAR = opts.cleanGear ~= false or nil,
      REVIEW = opts.cleanReview ~= false or nil,
      ["GEAR-CANDIDATE"] = (opts.cleanGear ~= false and opts.cleanSkipCandidates == false) or nil }
  elseif batch == "dispose" then return { MARKED = true }
  elseif batch == "markall" then return { REFUSED = true } end
  return {}
end

-- Category order of the confirmation screen.
M.ORDER = { "SELL", "GEAR-CANDIDATE", "GEAR", "REVIEW", "REFUSED", "MARKED" }

-- gearLevelMargin: a GEAR item at most `margin` levels above the character.
local function justAbove(item, opts)
  local margin, level = tonumber(opts.gearLevelMargin), tonumber(opts.level)
  if not margin or margin <= 0 or not level or not item.level then return false end
  return item.level > level and item.level - level <= margin
end

function M.candidates(batch, freshScan, ctx, opts)
  ctx, opts = ctx or {}, opts or {}
  local out = {}
  local excluded = { candidates = {}, level = {} }
  local b = M.BATCHES[batch]
  if not b then return out, excluded end
  local cats = M.batchCategories(batch, opts)
  local sellCandidates = cats["GEAR-CANDIDATE"] == true
  for _, item in ipairs(freshScan and freshScan.inventory or {}) do
    local details = ctx.lookup and ctx.lookup(item) or nil
    local v = M.verdict(item, details, ctx)
    local function snap()
      local c = v.candidate
      return M.snapshot(item, {
        category = v.category, reason = v.reason, keeper = v.keeper,
        value = details and details.value,
        score = (c and c.score) or (details and details.score),
        above = (opts.level ~= nil and item.level ~= nil and item.level > opts.level) or nil,
      })
    end
    if batch == "clean" and v.category == "GEAR-CANDIDATE" and not sellCandidates then
      -- Would be offered if inveq had not named it: show it as excluded.
      if M.check("sell", item, details, v, { sellCandidates = true }) then
        excluded.candidates[#excluded.candidates + 1] = snap()
      end
    elseif cats[v.category] and M.check(b.action, item, details, v, { sellCandidates = sellCandidates }) then
      if batch == "clean" and (v.category == "GEAR" or v.category == "GEAR-CANDIDATE") and justAbove(item, opts) then
        excluded.level[#excluded.level + 1] = snap()
      else
        out[#out + 1] = snap()
      end
    end
  end
  -- Group by category, inventory order inside.
  local rank = {}
  for i, c in ipairs(M.ORDER) do rank[c] = i end
  for i, t in ipairs(out) do t.order = i end
  table.sort(out, function(a, b2)
    if a.category ~= b2.category then return (rank[a.category] or 99) < (rank[b2.category] or 99) end
    return a.order < b2.order
  end)
  for _, t in ipairs(out) do t.order = nil end
  return out, excluded
end

M.NOTHING = {
  clean = "nothing eligible to sell",
  dispose = "nothing is marked for disposal",
  markall = "no refused items to mark",
}

function M.prepare(batch, freshScan, ctx, now, opts)
  ctx, opts = ctx or {}, opts or {}
  local b = M.BATCHES[batch]
  if not b then return nil, "unknown batch " .. tostring(batch) end
  local targets, excluded = M.candidates(batch, freshScan, ctx, opts)
  local nExcluded = #excluded.candidates + #excluded.level
  if #targets == 0 then
    if nExcluded > 0 then
      return nil, string.format("%s (%d excluded: %d named by aard-inveq, %d just above your level)",
        M.NOTHING[batch], nExcluded, #excluded.candidates, #excluded.level)
    end
    return nil, M.NOTHING[batch]
  end
  local total, gear = 0, false
  for _, t in ipairs(targets) do
    total = total + (tonumber(t.value) or 0)
    if t.category == "GEAR" or t.category == "GEAR-CANDIDATE" then gear = true end
  end
  local p = { kind = batch, action = b.action, created = now, targets = targets, total = total, gear = gear }
  if batch == "clean" then
    p.excluded = excluded
    p.excludedIds = {}
    for _, t in ipairs(excluded.candidates) do p.excludedIds[M.idString(t.id)] = "aard-inveq: " .. tostring(t.reason) end
    for _, t in ipairs(excluded.level) do p.excludedIds[M.idString(t.id)] = "just above your level" end
    p.sellCandidates = M.batchCategories(batch, opts)["GEAR-CANDIDATE"] == true
    p.candidates = ctx.candidates
    if opts.inveq then
      p.inveq = { available = opts.inveq.available == true, reason = opts.inveq.reason }
    end
    p.skipCandidates = opts.cleanSkipCandidates ~= false
  end
  return p
end

-- The ctx a pending batch is checked with: its own inveq list, exclusions
-- and sellCandidates, whatever the caller's ctx says.
function M.pendingCtx(pending, ctx)
  local c = {}
  for k, v in pairs(ctx or {}) do c[k] = v end
  if pending and pending.kind == "clean" then
    c.excluded = pending.excludedIds or {}
    c.sellCandidates = pending.sellCandidates == true
    if pending.candidates then c.candidates = pending.candidates end
  end
  return c
end

-- Whether a pending batch may still run: not expired, and every target
-- passes revalidate() against `freshScan` (when given). reasons: list.
function M.checkPending(pending, freshScan, ctx, now)
  if not pending then return false, { "nothing pending" } end
  if now and pending.created and now - pending.created > M.EXPIRY then
    return false, { "expired (" .. M.EXPIRY .. " s)" }
  end
  if not freshScan then return true, {} end
  ctx = M.pendingCtx(pending, ctx)
  local reasons = {}
  for _, t in ipairs(pending.targets) do
    local ok, why = M.revalidate(pending.action, t, freshScan, ctx)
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

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

M.GEAR_REMINDER = "Gear is included: run eqcheck and keep your upgrades first."
M.EXCLUDED_INVEQ = "Excluded (inveq says these may be upgrades): "
M.EXCLUDED_LEVEL = "Excluded (just above your level): "

-- The prominent reminder when aard-inveq could not check the gear.
function M.unavailableReminder(reason)
  return {
    "!! aard-inveq not available (" .. tostring(reason) .. "): the gear in this list was NOT checked for upgrades. !!",
    "!! " .. M.GEAR_REMINDER .. " !!",
  }
end

function M.confirmLines(pending)
  local lines = {}
  local function add(l) lines[#lines + 1] = l end
  local n = #pending.targets
  if pending.kind == "clean" then
    add({ seg(string.format("invclean clean: %s would be offered to this shop, one sell command per object id:",
      plural(n, "item")), "white") })
  elseif pending.kind == "dispose" then
    add({ seg(string.format("invclean dispose: %s marked for disposal:", plural(n, "item")), "white") })
  else
    add({ seg(string.format("Mark %s refused by a shop for disposal:", plural(n, "item")), "white") })
  end
  local current
  for _, t in ipairs(pending.targets) do
    if pending.kind == "clean" and t.category ~= current then
      current = t.category
      local c = 0
      for _, u in ipairs(pending.targets) do if u.category == current then c = c + 1 end end
      add({ seg("  " .. current .. " (" .. c .. ")", "cyan") })
    end
    local indent = pending.kind == "clean" and "    " or "  "
    local l = { seg(indent .. t.name, "green"), seg("  lvl " .. tostring(t.level), "grey"),
      seg("  id " .. M.idString(t.id), "grey") }
    if pending.kind == "clean" then
      if t.category == "GEAR-CANDIDATE" then
        l[#l + 1] = seg("  score " .. tostring(t.score or "?"), "grey")
        l[#l + 1] = seg("  " .. tostring(t.reason), "red")
        if t.above then l[#l + 1] = seg("  (above your level)", "red") end
      elseif t.category == "GEAR" then
        l[#l + 1] = seg("  score " .. tostring(t.score or "?"), "grey")
        if t.above then l[#l + 1] = seg("  (above your level)", "red") end
      end
      l[#l + 1] = seg("  list value " .. tostring(t.value or "?"), "yellow")
      if t.category == "REFUSED" and t.keeper then l[#l + 1] = seg("  (refused by " .. t.keeper .. ")", "grey") end
    else
      l[#l + 1] = seg("  (" .. tostring(t.reason) .. ")", "grey")
    end
    add(l)
  end
  if pending.kind == "clean" then
    add({ seg(string.format("Count: %d. Total list value: %d gold (from invdetails; NOT the shop price, shops pay less).",
      n, pending.total), "yellow") })
    local ex = pending.excluded
    if ex and #ex.candidates > 0 then
      add({ seg(M.EXCLUDED_INVEQ .. #ex.candidates, "cyan") })
      for _, t in ipairs(ex.candidates) do
        add({ seg("    " .. t.name, "green"), seg("  lvl " .. tostring(t.level), "grey"),
          seg("  id " .. M.idString(t.id), "grey"), seg("  (" .. tostring(t.reason) .. ")", "grey") })
      end
    end
    if ex and #ex.level > 0 then
      add({ seg(M.EXCLUDED_LEVEL .. #ex.level, "cyan") })
      for _, t in ipairs(ex.level) do
        add({ seg("    " .. t.name, "green"), seg("  lvl " .. tostring(t.level), "grey"),
          seg("  id " .. M.idString(t.id), "grey") })
      end
    end
    if pending.gear then
      local inv = pending.inveq
      if inv and not inv.available then
        for _, text in ipairs(M.unavailableReminder(inv.reason)) do add({ seg(text, "red") }) end
      elseif not (inv and inv.available and pending.skipCandidates) then
        add({ seg(M.GEAR_REMINDER, "red") })
      end
    end
    add({ seg("clean only sells: nothing is dropped or sacrificed. Items the shop refuses are listed afterwards.", "grey") })
  elseif pending.kind == "dispose" then
    add({ seg(string.format("Count: %d. These items will be dropped and sacrificed. This cannot be undone.", n), "red") })
  else
    add({ seg(string.format("Count: %d. Marking sends nothing to the game; invclean dispose disposes of marked items later.", n), "white") })
  end
  if pending.kind ~= "markall" then
    add({ seg("Items are checked again against a fresh invdata before anything is sent.", "grey") })
  end
  add({ seg("[confirm]", "cyan", { confirm = true }, "go ahead with these " .. n),
    seg("  "), seg("[cancel]", "cyan", { cancel = true }, "forget this list"),
    seg("   or type: invclean confirm / invclean cancel (expires in " .. M.EXPIRY .. " s)", "grey") })
  return lines
end

return M
