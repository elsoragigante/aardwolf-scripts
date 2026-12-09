-- aard.ic: invclean on the inventory model (Session C). Lua 5.1, no Mudlet
-- APIs: the glue injects the gate, timers, the clock, output and file paths.
--
-- The features of aard-invclean 0.5.0 (plan, clean, dispose, mark, unmark,
-- marks, keep <id>, deep, cache, rules, stop, log, debug, help, the report)
-- run here with the SAME pure modules (aard.ic_*: classify, actions, plan,
-- execute, marks, cache, rules, report, gear, messages) and the same text.
-- What changed (docs/api.md, "Session C"):
--
--   1. No own inventory scan. Carried items, keys and bag contents come from
--      the model (aard.engine), turned into aard-invclean's scan result
--      shape by IC:view(). When the model is trusted (invmon events on, not
--      uncertain, nothing dirty) nothing is read. Otherwise only what is not
--      fresh is re-read with the engine's diff machinery: dirty items where
--      they are; without events invdata, keyring data and each bag's invdata
--      older than eqFreshSec; a model never scanned, uncertain or stale gets
--      the full scan (engine:ensure).
--   2. GEAR-CANDIDATE comes from the built-in eqcheck (aard.eq) through an
--      in-process call (q.api.public: the same pipeline, cache and timeout
--      handling the `inveq` shim had), not through the `inveq` global.
--   3. VERIFY BEFORE EVERY MUTATING ACTION. Before each keep / sell /
--      dispose (drop + its sacrifice) ONE read: `invdata`, or `invdata <bag>`
--      when the model says the item is in a bag, applied to the model
--      (engine:verifyScopes). Then the item must still be carried, with the
--      same name, level, type, flags and category as in the plan, and pass
--      aard-invclean's check (actions.revalidate) on the fresh model. A
--      change the model expected (an event, our own earlier action) skips
--      the item (nothing sent, "re-planned"); one it did not expect stops
--      the run as an anomaly. verifyEvery > 1 reads before the first action,
--      every Nth, and right after anything unexpected.
--   4. Replies: {invmon}/{invitem} lines are the model's, never an anomaly;
--      success is decided from the reply TEXT matched by item name
--      (aard.ic_execute); the invmon events then confirm it (sold, dropped:
--      {invmon}3 for that id; keep: an {invitem} row with K). A missing or
--      mismatching event goes to drift.log and actions.log, never stops.
--
--   local ic = icmod.new{ engine, config, clock, timer, cancelTimer,
--     send = gate,                        -- gate(cmd [, "invclean"])
--     say = fn(text), sayLater = fn(entry),   -- entry: text or colored lines
--     paths = { rules, cache, marks, log, unknown },
--     mkdir = fn(), mkdirFor = fn(dir),   -- the data folder
--     eq = fn() -> aard.eq or nil,        -- nil: the built-in eqcheck is off
--     eqOffReason = fn() -> text or nil,  -- why it is off (the old aard-inveq)
--     charLevel = fn() -> level or nil }
--   ic:command(args)    the `invclean` alias
--   ic:click(kind, idstr), ic:prepare(batch), ic:confirm(), ic:cancel()  (links)
local util = require("aard.util")
local modelmod = require("aard.model")
local enginemod = require("aard.engine")
local icscan = require("aard.ic_scan")
local report = require("aard.ic_report")
local rulesmod = require("aard.ic_rules")
local cachemod = require("aard.ic_cache")
local plan = require("aard.ic_plan")
local actions = require("aard.ic_actions")
local execute = require("aard.ic_execute")
local actionlog = require("aard.ic_actionlog")
local marksmod = require("aard.ic_marks")
local gear = require("aard.ic_gear")

local M = {}

local IC = {}
IC.__index = IC

M.EQ_OFF = "the built-in eqcheck is off (the old aard-inveq is installed)"

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

function M.new(o)
  local ic = setmetatable({}, IC)
  ic.engine = assert(o.engine, "ic.new: engine is required")
  ic.config = assert(o.config, "ic.new: config is required")
  ic.clock = o.clock or os.time
  ic.timer = assert(o.timer, "ic.new: timer is required")
  ic.cancelTimerFn = o.cancelTimer
  ic.gate = assert(o.send, "ic.new: send is required")
  ic.say = o.say or function() end
  ic.sayLater = o.sayLater or ic.say
  ic.echo = o.echo or ic.say
  ic.paths = o.paths or {}
  ic.mkdir = o.mkdir or function() end
  ic.mkdirFor = o.mkdirFor
  ic.eqFn = o.eq or function() return nil end
  ic.eqOffReason = o.eqOffReason or function() return nil end
  ic.charLevelFn = o.charLevel or function() return nil end
  ic.debug = false
  ic.pending = nil
  ic.linkIndex = {}
  ic.actionActive = false
  ic.refusedSends = {}
  ic.gearWait = nil
  ic.gearInfo = nil
  ic.run = nil            -- the action run in progress (verify bookkeeping)
  ic.modelWait = nil      -- an engine read started by invclean
  ic.stats = { verifies = 0, verifySkipped = 0, runs = 0 }
  -- The executor's settings: the user's, plus the fixed reply timeout.
  ic.execConfig = setmetatable({ actionTimeout = 3 }, { __index = ic.config })
  ic.log = actionlog.new{ path = ic.paths.log, unknownPath = ic.paths.unknown, now = ic.clock }
  ic.scanner = icscan.new{
    send = function(cmd) return ic:send(cmd) end,
    timer = ic.timer, cancelTimer = ic.cancelTimerFn, clock = ic.clock, config = ic.config,
    onEvent = function(kind, text)
      if kind == "refused" then
        ic.sayLater("refused to send '" .. tostring(text) .. "' (read-only)")
      elseif ic.debug then
        ic.sayLater("debug " .. kind .. ": " .. tostring(text))
      end
    end,
  }
  ic.executor = execute.new{
    send = function(cmd) return ic:send(cmd, "invclean") end,
    timer = ic.timer, cancelTimer = ic.cancelTimerFn, config = ic.execConfig,
    onLog = function(kind, text)
      ic:logAction(kind, text)
      if ic.debug and kind ~= "RECV" then ic.sayLater("debug " .. kind .. ": " .. tostring(text)) end
    end,
    onUnknown = function(cmd, lines, why)
      ic.mkdir()
      pcall(ic.log.unknown, ic.log, cmd, lines, why)
    end,
  }
  ic.removeFeeder = ic.engine:addFeeder{
    -- Action replies are watched, never consumed or hidden. observe runs
    -- before the engine's own reads see the line, so an action started by
    -- a verify read that ends on this very line does not take the line as
    -- its reply (aard-invclean's rule).
    observe = function(line)
      if ic.executor:wantsLines() then ic.executor:feed(line) end
    end,
    wantsLines = function() return ic.scanner:wantsLines() end,
    feed = function(line) return ic.scanner:feed(line) end,
    -- our reads (the deep scan) and the moment between the model's reads
    -- and it: a bare prompt then is ours (aard-invclean's four leftover
    -- prompts); action replies' prompts are not hidden (as before)
    isBusy = function() return ic.scanner:isRunning() or ic.modelWait ~= nil end,
  }
  ic.removeListener = ic.engine:onEvent(function(ev) ic:onEvent(ev) end)
  return ic
end

---------------------------------------------------------------------------
-- Sending and logging

function IC:logAction(kind, text)
  self.mkdir()
  pcall(self.log.write, self.log, kind, text)
end

-- The glue's gate tells us about every command it let through (the engine's
-- reads included): while actions run, the reads go to actions.log as
-- aard-invclean logged its own (the executor logs the actions itself).
function IC:onSent(cmd, purpose)
  if self.actionActive and purpose ~= "invclean" then self:logAction("SEND", cmd) end
end

-- Every command of invclean goes through here, then the glue's gate.
function IC:send(cmd, purpose)
  local ok = self.gate(cmd, purpose)
  if ok == false then
    self.refusedSends[#self.refusedSends + 1] = cmd
    self:logAction("REFUSED", tostring(cmd))
  end
  return ok
end

function IC:isBusy()
  return self.scanner:isRunning() or self.executor:isRunning() or self.gearWait ~= nil
    or self.modelWait ~= nil
end

---------------------------------------------------------------------------
-- The model as aard-invclean's scan result.

local function copyFlags(f)
  local t = {}
  for k, v in pairs(f or {}) do t[k] = v end
  return t
end

local function rowOf(it, m, now)
  local left = m:timeLeft(it, now)
  return { id = it.id, flags = copyFlags(it.flags), flagString = it.flagString, rawName = it.rawName,
    name = it.name, level = it.level, type = it.type, typeName = it.typeName, unique = it.unique,
    wearloc = it.wearloc or -1, timer = left and math.floor(left) or -1, containerId = it.containerId }
end
M.rowOf = rowOf

-- { status = "ok", inventory, keys, containers = { { item, status, items } },
--   errors, sent } from the model, in first-seen order.
function IC:view()
  local m, now = self.engine.model, self.clock()
  local inv, keys, containers = {}, {}, {}
  for _, it in ipairs(m:carried()) do
    local r = rowOf(it, m, now)
    inv[#inv + 1] = r
    if it.type == 11 then
      local items = {}
      for _, x in ipairs(m:contents(it.id)) do items[#items + 1] = rowOf(x, m, now) end
      containers[#containers + 1] = { item = r, status = "ok", items = items }
    end
  end
  for _, it in ipairs(m:keyring()) do keys[#keys + 1] = rowOf(it, m, now) end
  return { status = "ok", inventory = inv, keys = keys, containers = containers, errors = {}, sent = {} }
end

-- What the model needs before invclean uses it: "ok", "seed" (a full scan
-- through engine:ensure), or a list of scopes to re-read.
function IC:modelNeeds()
  local e, m = self.engine, self.engine.model
  if not m:isSeeded() or e:isStale() then return "seed" end
  local scopes, seen = {}, {}
  local function add(sc)
    local k = enginemod.scopeKey(sc)
    if not seen[k] then seen[k] = true; scopes[#scopes + 1] = sc end
  end
  for _, it in ipairs(m:dirtyItems()) do
    local loc = modelmod.location(it)
    if loc == "bag" then add({ bag = it.containerId })
    elseif loc == "carried" or loc == "keyring" then add(loc) end
  end
  if e.toggle.state ~= "on" then
    local fresh, now = tonumber(self.config.eqFreshSec) or 10, self.clock()
    local function stale(sc)
      local at = e.scopeReadAt[enginemod.scopeKey(sc)]
      return not at or now - at > fresh
    end
    if stale("carried") then add("carried") end
    if stale("keyring") then add("keyring") end
    for _, it in ipairs(m:carried()) do
      if it.type == 11 and stale({ bag = it.id }) then add({ bag = it.id }) end
    end
  end
  if #scopes == 0 then return "ok" end
  return scopes
end

-- Bags carried now whose contents were never read since `since`.
function IC:unreadBags(since)
  local out = {}
  for _, it in ipairs(self.engine.model:carried()) do
    if it.type == 11 then
      local at = self.engine.scopeReadAt[enginemod.scopeKey({ bag = it.id })]
      if not at or (since and at < since) then out[#out + 1] = { bag = it.id } end
    end
  end
  return out
end

-- Make the model ready (zero commands when trusted), then cb(true) or
-- cb(false, why).
function IC:readyModel(cb)
  local needs = self:modelNeeds()
  local token = {}
  local function done(ok, why)
    if self.modelWait ~= token then return end
    self.modelWait = nil
    -- After a read, the deep scan keeps its pace from it (as aard-invclean's
    -- own scanner did): lines still arriving with that reply are never taken
    -- for an invdetails reply.
    if needs ~= "ok" then self.scanner.lastSend = self.clock() end
    cb(ok, why)
  end
  self.modelWait = token
  if needs == "ok" then
    self.timer(0, function() done(true) end)
  elseif needs == "seed" then
    self.engine:ensure(function(ok, err) done(ok, err) end)
  else
    self.engine:readScopes(needs, function(ok, err)
      if not ok then return done(false, err) end
      -- invdata may have shown a bag the model had not read yet.
      local bags = self.engine.toggle.state ~= "on" and self:unreadBags(nil) or {}
      if #bags == 0 then return done(true) end
      self.engine:readScopes(bags, function(ok2, err2) done(ok2, err2) end)
    end)
  end
end

---------------------------------------------------------------------------
-- Files: cache, marks, rules

function IC:getCache()
  if self.detailsCache then return self.detailsCache end
  local ok, c, warn = pcall(cachemod.load, self.paths.cache)
  if not ok then c, warn = cachemod.new(), "cache.lua unreadable, starting empty" end
  self.detailsCache = c
  return c, warn
end

function IC:saveCache()
  local c = self.detailsCache
  if not c then return end
  self.mkdir()
  local ok, err = c:save(self.paths.cache, self.clock())
  if not ok then self.sayLater("could not save the cache: " .. tostring(err)) end
end

function IC:getMarks()
  if self.marks then return self.marks end
  local ok, m, warn = pcall(marksmod.load, self.paths.marks)
  if not ok then m, warn = marksmod.new(), "marks.lua unreadable: ignored, starting with no marks" end
  if warn then self.sayLater(warn) end
  self.marks = m
  return m
end

function IC:saveMarks()
  self.mkdir()
  local ok, err = self:getMarks():save(self.paths.marks)
  if not ok then self.sayLater("could not save " .. tostring(self.paths.marks) .. ": " .. tostring(err)) end
end

function IC:loadRules()
  local msgs = {}
  self.mkdir()
  local wrote, err = rulesmod.ensureFile(self.paths.rules, self.mkdirFor)
  if wrote then
    msgs[#msgs + 1] = "created " .. self.paths.rules .. " from the template"
  elseif wrote == nil then
    msgs[#msgs + 1] = "could not write " .. self.paths.rules .. ": " .. tostring(err)
  end
  local ok, r, msg, warnings = pcall(rulesmod.load, self.paths.rules)
  if not ok then
    r, msg, warnings = rulesmod.defaults(), "rules.lua could not be read, using defaults", nil
  end
  if msg then msgs[#msgs + 1] = msg end
  for _, w in ipairs(warnings or {}) do msgs[#msgs + 1] = "rules.lua: " .. w end
  return r, msgs
end

function IC:quietRules()
  local ok, r = pcall(rulesmod.load, self.paths.rules)
  if ok and r then return r end
  return rulesmod.defaults()
end

function IC:ctxFor(rules)
  local c = self:getCache()
  return { rules = rules, marks = self:getMarks().entries,
    lookup = function(item) return c:get(item) end,
    candidates = self.gearInfo and self.gearInfo.byId or nil }
end

function IC:cleanOpts(info)
  local cfg = self.config
  return { cleanGear = cfg.cleanGear ~= false, cleanReview = cfg.cleanReview ~= false,
    level = self.charLevelFn(), cleanSkipCandidates = cfg.cleanSkipCandidates ~= false,
    gearLevelMargin = tonumber(cfg.gearLevelMargin) or 0, inveq = info }
end

function IC:refreshMarks(result, rules)
  local m = self:getMarks()
  local changed = m:cleanup(result) > 0
  local auto = actions.autoMarks(result, self:ctxFor(rules or self:quietRules()))
  if m:syncAuto(auto, self.clock()) then changed = true end
  if changed then self:saveMarks() end
end

-- The plan's link snapshots also remember the flags and the category, for
-- the verify before an action (Session C).
function IC:annotate(snap, row, ctx)
  if not snap or not row then return snap end
  snap.flagString = row.flagString
  if ctx and not snap.category then
    local details = ctx.lookup and ctx.lookup(row) or nil
    snap.category = actions.verdict(row, details, ctx).category
  end
  return snap
end

function IC:rememberLinks(model, view, ctx)
  local rows = {}
  for _, r in ipairs(view and view.inventory or {}) do rows[actions.idString(r.id) or ""] = r end
  for id, snap in pairs(model.index or {}) do
    self.linkIndex[id] = self:annotate(snap, rows[id], ctx)
  end
end

function IC:checkPendingAgainst(result)
  local p = self.pending
  if not p then return end
  local ok, reasons = actions.checkPending(p, result, self:ctxFor(self:quietRules()), self.clock())
  if not ok then
    self.pending = nil
    self.sayLater("the pending " .. p.kind .. " batch was cancelled, nothing was sent: "
      .. table.concat(reasons, "; "))
  end
end

---------------------------------------------------------------------------
-- The built-in eqcheck (GEAR-CANDIDATE)

-- Why nothing of ours may start now, or nil.
function IC:blocked()
  if self.gearWait then return "waiting for aard-inveq (invclean stop aborts)" end
  local q = self.eqFn()
  if q and q:isBusy() then
    return "aard-inveq is scanning (eqcheck, a lookup or a recording); try again when it is done"
  end
  return nil
end

-- Ask the built-in eqcheck which gear is an upgrade (in process: the same
-- pipeline, cache, maxAge and timeout semantics the `inveq` shim had), then
-- fn(info, async). Strictly one after the other.
function IC:withGear(fn)
  local q = self.eqFn()
  local api = q and q.api and q.api.public or nil
  local token = {}
  local sync = true
  self.gearWait = token
  if api ~= nil then self.say("asking aard-inveq which gear is an upgrade (invclean sends nothing meanwhile)") end
  token.handle = gear.inveqCandidates({
    api = api,
    timeout = tonumber(self.config.inveqTimeoutSec) or 30,
    timer = self.timer,
    cancelTimer = self.cancelTimerFn,
  }, function(info)
    if self.gearWait ~= token then return end
    self.gearWait = nil
    if not q and not info.available and info.reason == "not installed" then
      info.reason = self.eqOffReason() or info.reason
    end
    self.lastInveq = info
    self.gearInfo = info.available and info or nil
    if not info.available then
      local out = sync and self.say or self.sayLater
      out(gear.unavailableLine(info.reason))
    end
    fn(info, not sync)
  end)
  sync = false
end

function IC:cancelGearWait()
  local w = self.gearWait
  if not w then return false end
  self.gearWait = nil
  if w.handle then pcall(w.handle.cancel) end
  return true
end

---------------------------------------------------------------------------
-- The model first, then fn(view). (aard-invclean's scanThen.)

function IC:modelThen(startText, fn, opts)
  opts = opts or {}
  local out = opts.later and self.sayLater or self.say
  if self.executor:isRunning() and not opts.duringActions then
    out("actions are running (invclean stop aborts); nothing else is sent meanwhile")
    if opts.onFail then opts.onFail() end
    return
  end
  local why = self:blocked()
  if not why and (self.scanner:isRunning() or self.modelWait or self.engine.job) then
    why = "a scan is already running"
    out(why)
    if opts.onFail then opts.onFail() end
    return
  end
  if why then
    out(why .. "; nothing sent")
    if opts.onFail then opts.onFail() end
    return
  end
  out(startText)
  self:readyModel(function(ok, err)
    if not ok then
      if string.find(tostring(err), "stopped", 1, true) then
        self.sayLater("stopped")
      else
        self.sayLater("scan failed: " .. tostring(err))
      end
      if opts.onFail then opts.onFail() end
      return
    end
    local result = self:view()
    self.lastScan = result
    self:refreshMarks(result)
    if not opts.skipPending then self:checkPendingAgainst(result) end
    fn(result)
  end)
end

-- After the model: invdetails for the items that need it and are not cached.
function IC:runDeep(view, rules, done)
  local c, warn = self:getCache()
  if warn then self.sayLater(warn) end
  local cfg = self.config
  local sel = plan.select(view.inventory or {}, rules, c, cfg.deepMax)
  local function finished(deepResult)
    self:saveCache()
    if deepResult and deepResult.status == "stopped" then
      self.sayLater("stopped (" .. deepResult.fetched .. " of " .. deepResult.total .. " read and cached)")
      return
    end
    local notes = {}
    if deepResult and deepResult.status ~= "ok" then
      notes[#notes + 1] = string.format("deep scan %s after %d of %d: rerun to continue",
        deepResult.status, deepResult.fetched, deepResult.total)
      for _, e in ipairs(deepResult.errors) do notes[#notes + 1] = e end
    end
    if sel.left > 0 then
      notes[#notes + 1] = string.format(
        "%s still need details (deepMax %d): rerun to continue, cached items are skipped",
        plural(sel.left, "item"), cfg.deepMax)
    end
    done(sel, deepResult, notes)
  end
  if #sel.fetch == 0 then return finished(nil) end
  self.sayLater(string.format("deep scan: reading %s with invdetails (%d cached)",
    plural(#sel.fetch, "item"), sel.cached))
  local ok, why = self.scanner:deep(sel.fetch, {
    onItem = function(item, details) c:put(item, details, self.clock()) end,
  }, finished)
  if not ok then self.sayLater(why) end
end

---------------------------------------------------------------------------
-- Commands

function IC:start()
  self:modelThen("reading inventory, keyring and containers", function(result)
    local model = report.model(result, self.config)
    self.lastModel = model
    local lines = report.build(model, self.config)
    self.lastReport = lines
    self.sayLater(lines)
  end)
end

function IC:deep()
  local rules, msgs = self:loadRules()
  for _, m in ipairs(msgs) do self.say(m) end
  self:modelThen("reading inventory, then invdetails for unkept items", function(result)
    self:runDeep(result, rules, function(sel, deepResult, notes)
      local read = deepResult and deepResult.fetched or 0
      self.sayLater(string.format("deep scan done: %d read, %d cached, %d needed details",
        read, sel.cached, sel.needed))
      for _, n in ipairs(notes) do self.sayLater(n) end
    end)
  end)
end

function IC:preflight()
  if self.executor:isRunning() then
    return "actions are running (invclean stop aborts); nothing else is sent meanwhile"
  end
  if self.scanner:isRunning() or self.modelWait or self.engine.job then return "a scan is already running" end
  return self:blocked()
end

function IC:plan(all)
  local b = self:preflight()
  if b then return self.say(b) end
  local rules, msgs = self:loadRules()
  self.lastRules = rules
  for _, m in ipairs(msgs) do self.say(m) end
  self:withGear(function(info, async)
    self:modelThen("planning (read-only): reading inventory, keyring, containers and invdetails",
      function(result)
        self:runDeep(result, rules, function(_, _, notes)
          self:refreshMarks(result, rules)
          local c = self:getCache()
          local co = self:cleanOpts(info)
          local model = plan.model(result, {
            rules = rules,
            lookup = function(item) return c:get(item) end,
            level = co.level,
            deepNotes = notes,
            marks = self:getMarks().entries,
            now = self.clock(),
            cleanGear = co.cleanGear,
            cleanReview = co.cleanReview,
            inveq = info,
            cleanSkipCandidates = co.cleanSkipCandidates,
            gearLevelMargin = co.gearLevelMargin,
          })
          self.lastPlan = model
          self:rememberLinks(model, result, self:ctxFor(rules))
          local lines = plan.build(model, { all = all, links = true })
          self.lastReport = lines
          self.sayLater(lines)
        end)
      end, { later = async })
  end)
end

function IC:rulesInfo()
  local rules, msgs = self:loadRules()
  self.say("rules file: " .. self.paths.rules)
  for _, m in ipairs(msgs) do self.say(m) end
  for _, l in ipairs(rulesmod.summary(rules)) do self.say("  " .. l) end
end

local function ago(seconds)
  seconds = math.max(0, math.floor(seconds))
  if seconds < 120 then return seconds .. " s" end
  if seconds < 7200 then return math.floor(seconds / 60) .. " min" end
  if seconds < 172800 then return math.floor(seconds / 3600) .. " h" end
  return math.floor(seconds / 86400) .. " days"
end

function IC:cacheInfo(rest)
  local c, warn = self:getCache()
  if warn then self.say(warn) end
  if rest == "clear" then
    c:clear()
    os.remove(self.paths.cache)
    self.say("cache cleared: " .. self.paths.cache)
    return
  end
  local oldest, newest = c:span()
  local age = "empty"
  if oldest then
    age = "newest " .. ago(self.clock() - newest) .. " old, oldest " .. ago(self.clock() - oldest) .. " old"
  end
  self.say(string.format("cache: %s, %s (%s)", plural(c:count(), "item"), self.paths.cache, age))
end

---------------------------------------------------------------------------
-- Actions. Every path: the model -> actions.revalidate -> the executor,
-- which before each step re-reads the item (verifyStep) and checks it again
-- right before sending.

function IC:busy()
  if self.executor:isRunning() then return "actions are running (invclean stop aborts)" end
  if self.scanner:isRunning() or self.modelWait or self.engine.job then return "a scan is already running" end
  return self:blocked()
end

function IC:beginActions(label)
  self.actionActive = true
  self:logAction("FLOW", label)
end

function IC:endActions()
  self.actionActive = false
end

function IC:sayLines(lines)
  local block = {}
  for _, l in ipairs(lines) do block[#block + 1] = { { text = l } } end
  self.sayLater(block)
end

function IC:printRefused(result, rules)
  local c = self:getCache()
  local model = plan.model(result, { rules = rules, lookup = function(item) return c:get(item) end,
    marks = self:getMarks().entries, now = self.clock() })
  if (model.counts.REFUSED or 0) == 0 then return end
  self:rememberLinks(model, result, self:ctxFor(rules))
  self.sayLater(plan.build(model, { links = true, only = { "REFUSED" } }))
  self.sayLater("Try them at another shop next time, or [mark for disposal] what nobody will buy.")
end

-- An entry of a verify report for `id`.
local function entryFor(rep, id)
  if not rep then return nil end
  for _, list in ipairs({ rep.added or {}, rep.removed or {}, rep.changed or {} }) do
    for _, e in ipairs(list) do if e.id == id then return e end end
  end
  return nil
end

local function normFlags(s)
  local t = {}
  for ch in string.gmatch(s or "", "%a") do t[#t + 1] = ch end
  table.sort(t)
  return table.concat(t)
end

-- The item as the fresh model has it, compared with the plan's snapshot.
-- Returns a list of differences (empty: unchanged).
function IC:differences(target, ctx)
  local diffs = {}
  local it = self.engine.model:get(target.id)
  if not it then
    diffs[#diffs + 1] = "no longer in the inventory"
    return diffs
  end
  local loc = modelmod.location(it)
  if loc ~= "carried" then
    diffs[#diffs + 1] = loc == "bag" and "now inside a bag" or ("now " .. (loc == "worn" and "worn" or "on the keyring"))
    return diffs
  end
  if target.name ~= nil and it.name ~= target.name then diffs[#diffs + 1] = "name changed" end
  if target.level ~= nil and it.level ~= target.level then diffs[#diffs + 1] = "level changed" end
  if target.type ~= nil and it.type ~= target.type then diffs[#diffs + 1] = "type changed" end
  if target.flagString ~= nil and normFlags(it.flagString) ~= normFlags(target.flagString) then
    diffs[#diffs + 1] = "flags changed (" .. (target.flagString ~= "" and target.flagString or "none")
      .. " -> " .. (it.flagString ~= "" and it.flagString or "none") .. ")"
  end
  if target.category ~= nil and #diffs == 0 then
    local row = rowOf(it, self.engine.model, self.clock())
    local details = ctx.lookup and ctx.lookup(row) or nil
    local now = actions.verdict(row, details, ctx).category
    if now ~= target.category then
      diffs[#diffs + 1] = "category changed (" .. tostring(target.category) .. " -> " .. tostring(now) .. ")"
    end
  end
  return diffs
end

-- Before each step: the verify read (or, with verifyEvery > 1, the model
-- alone), then the comparison. done(nil) | done({ skip }) | done({ stop }).
function IC:verifyStep(step, ctx, done)
  local run = self.run
  self:checkConfirmations()
  local every = math.floor(tonumber(self.config.verifyEvery) or 1)
  local idText = actions.idString(step.target and step.target.id) or "?"
  local label = (step.kind == "dispose" and "drop" or step.kind) .. " " .. idText
  local it = self.engine.model:get(step.target.id)
  local mustRead = every <= 1 or run.count == 0 or run.needVerify or (run.count % every == 0)
    or self.engine.model.uncertain or (it and it.dirty)
  if run.count == 0 and run.verifiedAt == self.clock() and not run.needVerify then
    mustRead = false   -- the single action's read was just done (runSingle)
  end
  run.count = run.count + 1
  local function compare(rep)
    local diffs = self:differences(step.target, ctx)
    if #diffs == 0 then
      self.engine:hideNextPrompt()
      return done(nil)
    end
    local text = table.concat(diffs, "; ")
    self:logAction("VERIFY", label .. ": " .. text)
    local e = entryFor(rep, step.target.id) or run.unexpected[step.target.id]
    if e and not e.expected then
      run.needVerify = true
      return done({ stop = "the inventory changed in a way the model did not expect before '" .. label
        .. "': " .. text .. "; nothing sent" })
    end
    return done({ skip = "changed since the plan: " .. text .. "; re-planned, nothing sent" })
  end
  if not mustRead then
    if run.verifiedAt == self.clock() and run.count == 1 then return compare(nil) end
    self.stats.verifySkipped = self.stats.verifySkipped + 1
    run.skippedVerifies = run.skippedVerifies + 1
    self:logAction("VERIFY", label .. ": no read (verifyEvery " .. every .. "), checked against the model")
    return compare(nil)
  end
  local scope = (it and it.containerId) and { bag = it.containerId } or "carried"
  self.engine:verifyScopes({ scope }, { expected = run.acted, drift = self.engine.toggle.state == "on",
    label = "invclean verify before " .. label }, function(rep)
    if self.run ~= run then return end
    if rep.status ~= "ok" then
      return done({ stop = "could not re-read the inventory before '" .. label .. "' ("
        .. tostring(rep.error) .. "); nothing sent" })
    end
    self.stats.verifies = self.stats.verifies + 1
    run.verifies = run.verifies + 1
    run.needVerify = false
    for _, list in ipairs({ rep.added, rep.removed, rep.changed }) do
      for _, x in ipairs(list) do
        -- remembered for the rest of the run: an unexplained change of a
        -- target stays unexplained when its own step comes
        if not x.expected and run.targets[x.id] then run.unexpected[x.id] = x end
      end
    end
    if not rep.ok then
      run.needVerify = true
      self:logAction("DRIFT", string.format("verify before %s: +%d -%d ~%d not expected by the model",
        label, #rep.added, #rep.removed, #rep.changed))
    end
    compare(rep)
  end)
end

-- invmon confirmations ------------------------------------------------------

function IC:onEvent(ev)
  local run = self.run
  if not run then return end
  local id = ev.id or (ev.row and ev.row.id)
  if not id then return end
  local list = run.events[id] or {}
  run.events[id] = list
  list[#list + 1] = ev
  if not run.targets[id] then
    -- loot, a manual command: something besides our actions changed
    run.needVerify = true
  end
end

-- A step has its outcome from the reply text: what the events must show.
function IC:noteOutcome(record, status)
  local run = self.run
  if not run or not record.item then return end
  local id = record.item.id
  if status == "sold" or status == "disposed" or status == "kept" then run.acted[id] = true end
  if self.engine.toggle.state ~= "on" then return end
  run.confirm[#run.confirm + 1] = { id = id, status = status, name = record.item.name,
    cmd = (status == "kept" and "keep" or status == "disposed" and "drop" or "sell") }
end

local function confirmed(c, evs)
  local removed, kept, other = false, false, {}
  for _, ev in ipairs(evs or {}) do
    if ev.kind == "invmon" and ev.action == 3 then removed = true
    elseif ev.kind == "invitem" and ev.row and ev.row.flags and ev.row.flags.K then kept = true
    else other[#other + 1] = ev.text end
  end
  if c.status == "sold" or c.status == "disposed" then
    if removed then return true end
    return false, "no {invmon}3 (removed from inventory) arrived"
  elseif c.status == "kept" then
    if kept then return true end
    return false, "no {invitem} row with K arrived"
  elseif c.status == "refused" then
    if removed then return false, "{invmon}3 arrived although the shop refused" end
    return true
  end
  return true
end

-- Check the confirmations of the steps done so far (called before the next
-- step and at the end, so late tags have arrived). Never fatal.
function IC:checkConfirmations()
  local run = self.run
  if not run then return end
  local list = run.confirm
  run.confirm = {}
  local lines = {}
  for _, c in ipairs(list) do
    local ok, why = confirmed(c, run.events[c.id])
    if not ok then
      run.needVerify = true
      local text = string.format("%s %s (%s): the reply said %s, but %s", c.cmd, util.idString(c.id),
        tostring(c.name), c.status, why)
      lines[#lines + 1] = text
      self:logAction("CONFIRM", text)
    end
  end
  if #lines > 0 then self.engine:noteDrift("invclean invmon confirmation", lines) end
end

-- Run steps through the executor, then record the outcome in marks.lua,
-- summarise, and check the result with a fresh invdata.
function IC:runSteps(steps, ctx, rules, after, verified)
  local run = { count = 0, verifies = 0, skippedVerifies = 0, needVerify = false, acted = {},
    events = {}, confirm = {}, targets = {}, unexpected = {}, startedAt = self.clock(), verifiedAt = verified and self.clock() or nil }
  for _, s in ipairs(steps) do run.targets[s.target.id] = true end
  self.run = run
  self.stats.runs = self.stats.runs + 1
  local ok, why = self.executor:run(steps, function(kind, target)
    return actions.revalidate(kind, target, self:view(), ctx)
  end, function(result)
    self:checkConfirmations()
    run.endedAt = self.clock()
    self.lastRun = run
    self:logAction("TIMING", string.format("%d step%s, %d verify read%s, %d without a read, %.2f s",
      #steps, #steps == 1 and "" or "s", run.verifies, run.verifies == 1 and "" or "s",
      run.skippedVerifies, run.endedAt - run.startedAt))
    local m = self:getMarks()
    for _, r in ipairs(result.records) do
      if r.item then
        if r.status == "refused" then
          m:markRefused(r.item, r.keeper, self.clock())
        elseif r.status == "sold" or r.status == "disposed" or r.status == "kept" then
          m:remove(r.item.id)
        end
      end
    end
    self:saveMarks()
    local lines = execute.summary(result)
    for _, l in ipairs(lines) do self:logAction("RESULT", l) end
    self:sayLines(lines)
    self.sayLater("checking the result with a fresh invdata")
    local acted = run.acted
    self.engine:verifyScopes({ "carried" }, { expected = acted, drift = self.engine.toggle.state == "on",
      label = "invclean result" }, function(rep)
      if self.run == run then self.run = nil end
      if rep.status ~= "ok" then
        self.sayLater("scan " .. tostring(rep.status) .. ": " .. tostring(rep.error))
        return self:endActions()
      end
      local fresh = self:view()
      self.lastScan = fresh
      self:refreshMarks(fresh)
      local problems = execute.verify(result, fresh)
      for _, l in ipairs(problems) do self:logAction("VERIFY", l) end
      if #problems == 0 then
        self.sayLater("verified: the inventory matches the result above")
      else
        self:sayLines(problems)
      end
      if after then after(fresh) end
      self:endActions()
    end)
  end, {
    before = function(step, done) self:verifyStep(step, ctx, done) end,
    afterStep = function(record, status) self:noteOutcome(record, status) end,
  })
  if not ok then
    self.run = nil
    self.sayLater(why)
    self:endActions()
  end
end

function IC:applyLocal(kind, row, verdict)
  local m = self:getMarks()
  if kind == "mark" then
    local reason = verdict.category == "REFUSED" and verdict.keeper and ("refused by " .. verdict.keeper) or "user"
    m:markDispose(row, reason, self.clock())
  else
    local e = m:get(row.id)
    m:remove(row.id)
    if e and e.keeper then m:markRefused(row, e.keeper, e.time) end
  end
  self:saveMarks()
  self:logAction("MARK", kind .. " " .. actions.idString(row.id) .. " " .. row.name)
end

function IC:runSingle(kind, target)
  local b = self:busy()
  if b then return self.say(b .. "; nothing sent") end
  local rules, msgs = self:loadRules()
  for _, m in ipairs(msgs) do self.say(m) end
  self:beginActions(kind .. " " .. tostring(actions.idString(target.id)))
  self:modelThen("checking the item against a fresh invdata before '" .. kind .. "'", function(model)
    if actions.LOCAL[kind] then return self:single(kind, target, rules, model, false) end
    -- keep: the verify read now (one invdata, or invdata <bag> where the
    -- model has it), then aard-invclean's checks on the fresh model; the
    -- executor does not read again for this one step.
    local it = self.engine.model:get(tonumber(target.id) or target.id)
    local scope = (it and it.containerId) and { bag = it.containerId } or "carried"
    self.engine:verifyScopes({ scope }, { drift = self.engine.toggle.state == "on",
      label = "invclean verify before " .. kind .. " " .. tostring(actions.idString(target.id)) }, function(rep)
      if rep.status ~= "ok" then
        self.sayLater("scan " .. tostring(rep.status) .. ": " .. tostring(rep.error))
        return self:endActions()
      end
      self.stats.verifies = self.stats.verifies + 1
      local fresh = self:view()
      self.lastScan = fresh
      self:refreshMarks(fresh)
      self:single(kind, target, rules, fresh, true)
    end)
  end, { onFail = function() self:endActions() end })
end

function IC:single(kind, target, rules, result, verified)
  do
    local ctx = self:ctxFor(rules)
    local ok, why = actions.revalidate(kind, target, result, ctx)
    if not ok then
      self:logAction("SKIP", kind .. " " .. tostring(actions.idString(target.id)) .. ": " .. why)
      self.sayLater("not done: " .. tostring(target.name or actions.idString(target.id)) .. ": " .. why)
      return self:endActions()
    end
    if actions.LOCAL[kind] then
      self:applyLocal(kind, ok.item, ok.verdict)
      self.sayLater(string.format("%s: %s (id %s). Nothing was sent to the game.",
        kind == "mark" and "marked for disposal" or "unmarked", ok.item.name, actions.idString(ok.item.id)))
      return self:endActions()
    end
    local snap = actions.snapshot(ok.item)
    if target.name ~= nil then
      -- a link: the plan's flags and category must still hold
      snap.flagString, snap.category = target.flagString, target.category
      local diffs = self:differences(snap, ctx)
      if #diffs > 0 then
        local text = table.concat(diffs, "; ")
        self:logAction("SKIP", kind .. " " .. tostring(actions.idString(target.id)) .. ": " .. text)
        self.sayLater("not done: " .. tostring(target.name) .. ": " .. text)
        return self:endActions()
      end
    end
    self:runSteps({ { kind = kind, target = snap } }, ctx, rules, nil, verified)
  end
end

function IC:click(kind, idstr)
  if not actions.ACTIONS[kind] or type(idstr) ~= "string" or not actions.idString(idstr) then
    return self.say("refused: not a valid link; nothing sent")
  end
  local snap = self.linkIndex[idstr]
  if not snap then
    return self.say("id " .. idstr .. " is not in the last plan; run invclean plan again. Nothing sent.")
  end
  self:runSingle(kind, snap)
end

function IC:byId(kind, arg)
  if type(arg) ~= "string" or not string.find(arg, "^%d+$") or not actions.idString(arg) then
    return self.say("usage: invclean " .. kind .. " <object id>  (digits only, e.g. invclean " .. kind .. " 4001833296)")
  end
  self:runSingle(kind, { id = arg })
end

function IC:prepare(batch)
  if not actions.BATCHES[batch] then return self.say("unknown batch") end
  local b = self:busy()
  if b then return self.say(b) end
  self.pending = nil
  local rules, msgs = self:loadRules()
  for _, m in ipairs(msgs) do self.say(m) end
  local function go(info, async)
    self:modelThen("reading the inventory for " .. batch .. " (read-only)", function(result)
      self:runDeep(result, rules, function(_, _, notes)
        for _, n in ipairs(notes) do self.sayLater("note: " .. n) end
        self:refreshMarks(result, rules)
        local p, why = actions.prepare(batch, result, self:ctxFor(rules), self.clock(), self:cleanOpts(info))
        if not p then return self.sayLater(why .. ". Nothing sent.") end
        -- Session C: the flags of each target, for the verify before its action.
        local rows = {}
        for _, r in ipairs(result.inventory) do rows[actions.idString(r.id) or ""] = r end
        for _, t in ipairs(p.targets) do
          local r = rows[actions.idString(t.id) or ""]
          t.flagString = r and r.flagString or nil
        end
        self.pending = p
        self.sayLater(actions.confirmLines(p))
      end)
    end, { skipPending = true, later = async })
  end
  if batch == "clean" then self:withGear(go) else go(nil, false) end
end

function IC:cancel()
  if not self.pending then return self.say("nothing to cancel") end
  local kind = self.pending.kind
  self.pending = nil
  self.say(kind .. " cancelled; nothing was sent")
end

function IC:confirm()
  local p = self.pending
  if not p then return self.say("nothing to confirm") end
  local b = self:busy()
  if b then return self.say(b) end
  self.pending = nil
  local ok, reasons = actions.checkPending(p, nil, nil, self.clock())
  if not ok then
    return self.say("the " .. p.kind .. " list " .. table.concat(reasons, "; ")
      .. "; nothing sent. Run invclean " .. p.kind .. " again.")
  end
  local rules, msgs = self:loadRules()
  for _, m in ipairs(msgs) do self.say(m) end
  self:beginActions("batch " .. p.kind .. " (" .. #p.targets .. ")")
  self:modelThen(string.format("checking the %d item%s against a fresh invdata", #p.targets,
    #p.targets == 1 and "" or "s"), function(result)
    local ctx = actions.pendingCtx(p, self:ctxFor(rules))
    local good, why = actions.checkPending(p, result, ctx, self.clock())
    if not good then
      for _, r in ipairs(why) do self:logAction("INVALID", r) end
      self.sayLater("the " .. p.kind .. " list is no longer valid, nothing was sent:")
      self:sayLines(why)
      self.sayLater("run invclean " .. (p.kind == "markall" and "plan" or p.kind) .. " again to see the current list")
      return self:endActions()
    end
    if p.kind == "markall" then
      for _, t in ipairs(p.targets) do
        local r = actions.revalidate("mark", t, result, ctx)
        self:applyLocal("mark", r.item, r.verdict)
      end
      self.sayLater(string.format("marked %d item%s for disposal. Nothing was sent to the game; "
        .. "invclean dispose disposes of them.", #p.targets, #p.targets == 1 and "" or "s"))
      return self:endActions()
    end
    local steps = {}
    for _, t in ipairs(p.targets) do steps[#steps + 1] = { kind = p.action, target = t } end
    self.sayLater(string.format("sending %d %s action%s, %d ms apart (invclean stop aborts)",
      #steps, p.action, #steps == 1 and "" or "s", tonumber(self.config.actionDelayMs) or 300))
    self:runSteps(steps, ctx, rules, p.kind == "clean" and function(fresh)
      self:printRefused(fresh, rules)
    end or nil)
  end, { skipPending = true, onFail = function() self:endActions() end })
end

function IC:showLog()
  self.say("action log: " .. self.paths.log)
  local lines = actionlog.tail(self.paths.log, 20)
  if not lines or #lines == 0 then return self.say("(empty)") end
  for _, l in ipairs(lines) do self.echo(l) end
end

function IC:marksInfo(rest)
  local m = self:getMarks()
  if rest == "clear" then
    return self.say(string.format("this deletes all %d marks (disposal marks and remembered refusals). "
      .. "Type: invclean marks clear confirm", m:count()))
  end
  if rest == "clear confirm" then
    m:clear()
    os.remove(self.paths.marks)
    return self.say("marks cleared: " .. self.paths.marks)
  end
  local s = m:summary()
  self.say(string.format("marks: %d (%s)", s.total, self.paths.marks))
  local reasons = {}
  for r in pairs(s.dispose) do reasons[#reasons + 1] = r end
  table.sort(reasons)
  for _, r in ipairs(reasons) do self.say(string.format("  marked for disposal, %s: %d", r, s.dispose[r])) end
  self.say(string.format("  refused by a shop (not marked): %d", s.refused))
end

function IC:stop()
  local any = false
  if self.pending then
    self.pending = nil
    any = true
    self.say("pending batch cancelled")
  end
  if self:cancelGearWait() then
    any = true
    self.say("stopped waiting for aard-inveq (its own scan finishes by itself; inveq stop stops it)")
  end
  if self.scanner:stop() then any = true end
  local engineRead = self.modelWait ~= nil or (self.executor:isRunning() and self.engine.job ~= nil)
  if self.executor:stop() then any = true end
  if engineRead and self.engine:stop() then any = true end
  return any
end

function IC:setDebug(rest)
  if rest == "on" then
    self.debug = true
  elseif rest == "off" then
    self.debug = false
  end
  self.engine.log.debug = self.debug
  self.say("debug " .. (self.debug and "on: captured lines stay on screen, sends and captures are echoed" or "off"))
end

-- The `invclean` alias.
function IC:command(args)
  args = string.gsub(args or "", "^%s+", "")
  args = string.gsub(args, "%s+$", "")
  local verb, rest = string.match(args, "^(%S*)%s*(.-)$")
  verb = string.lower(verb or "")
  if verb == "" then
    self:start()
  elseif verb == "deep" then
    self:deep()
  elseif verb == "plan" then
    self:plan(string.lower(rest) == "all")
  elseif verb == "rules" then
    self:rulesInfo()
  elseif verb == "cache" then
    self:cacheInfo(string.lower(rest))
  elseif verb == "sell" then
    self.say("use invclean clean (it lists what would be sold and asks for confirmation)")
  elseif verb == "clean" or verb == "dispose" then
    if rest ~= "" then
      self.say("usage: invclean " .. verb .. "  (no arguments: it lists the items and asks for confirmation)")
    else
      self:prepare(verb)
    end
  elseif verb == "confirm" then
    self:confirm()
  elseif verb == "cancel" then
    self:cancel()
  elseif verb == "keep" or verb == "mark" or verb == "unmark" then
    self:byId(verb, rest)
  elseif verb == "marks" then
    self:marksInfo(string.lower(rest))
  elseif verb == "log" then
    self:showLog()
  elseif verb == "stop" then
    if not self:stop() then self.say("nothing to stop") end
  elseif verb == "debug" then
    self:setDebug(rest)
  else
    for _, text in ipairs(report.HELP) do self.say(text) end
  end
end

function IC:shutdown()
  pcall(function() self:cancelGearWait() end)
  pcall(function() self.executor:shutdown() end)
  pcall(function() self.scanner:shutdown() end)
  pcall(self.removeFeeder)
  pcall(self.removeListener)
end

return M
