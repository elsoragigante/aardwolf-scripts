-- aard.engine: the core of aard-scripts. Pure Lua 5.1, no Mudlet APIs: the
-- glue injects sending, timers, the clock and output.
--
-- It owns the inventory model and keeps it current:
--   * seeding scan (seed): invdata, eqdata, keyring data, invdata <bag>...;
--     on success the model is replaced atomically
--   * invmon events: {invmon}/{invitem} tags applied as they arrive
--   * verify: one `invdata`, diffed against the carried items, applied, and
--     any drift written to drift.log with the last events
--   * refresh: dirty items (an event for an unknown id, an "added" event
--     whose {invitem} never came) are re-read on their own (autoRefresh)
--   * the invmon toggle handshake, turned on at the first prompt (autoInvmon)
--
--   local e = engine.new{
--     config, clock, timer = function(sec, fn) return h end, cancelTimer,
--     send = gate,                 -- the glue's gate; returns false when refused
--     say = function(text) end,    -- one line for the user
--     appendDrift = function(text) end,
--     otherPackages = function() return { invclean = true } end,
--     appendUnverified = function(text) end,   -- unverified-events.log (Session C)
--   }
--   local d = e:feed(line)   -- { action = "keep"|"delete"|"strip", texts }
--
-- Nothing here changes the character. Future mutating features must call
-- verify immediately before acting and revalidate against its result.
local util = require("aard.util")
local prompt = require("aard.prompt")
local modelmod = require("aard.model")
local invmon = require("aard.invmon")
local toggle = require("aard.toggle")
local scan = require("aard.scan")
local screen = require("aard.screen")
local driftlog = require("aard.driftlog")
local aardlog = require("aard.log")
local unverified = require("aard.unverified")

local M = {}

local E = {}
E.__index = E

function M.new(o)
  local e = setmetatable({}, E)
  local cfg = assert(o.config, "engine.new: config is required")
  e.config = cfg
  e.clock = o.clock or os.time
  e.timer = assert(o.timer, "engine.new: timer is required")
  e.cancelTimerFn = o.cancelTimer
  e.send = assert(o.send, "engine.new: send is required")
  e.say = o.say or function() end
  e.appendDrift = o.appendDrift
  e.otherPackages = o.otherPackages or function() return {} end
  e.log = aardlog.new{ clock = e.clock, size = 300, sink = o.logSink }
  e.model = modelmod.new{ clock = e.clock, timerTolerance = cfg.timerToleranceSec }
  e.scanner = scan.new{ send = e.send, timer = e.timer, cancelTimer = e.cancelTimerFn,
    clock = e.clock, config = cfg,
    onEvent = function(kind, text) e.log:add(kind == "refused" and "warn" or "debug", kind .. ": " .. text) end }
  e.invmon = invmon.new{ model = e.model, clock = e.clock, timer = e.timer,
    cancelTimer = e.cancelTimerFn, config = cfg, log = e.log,
    onRefresh = function(reason) e:requestRefresh(reason) end }
  e.toggle = toggle.new{ send = e.send, timer = e.timer, cancelTimer = e.cancelTimerFn,
    timeout = cfg.invmonTimeout, onState = function(state, why) e:onToggleState(state, why) end }
  e.job = nil
  e.waiters = {}
  e.drifts = 0
  e.lastDrift = nil
  e.lastVerify = nil
  e.autoArmed = cfg.autoInvmon and true or false
  e.noEventsWarned = false
  e.invmonSkipped = nil
  e.refreshHandle = nil
  e.lastEventAt = nil
  e.feeders = {}         -- other line consumers (aard.eq): see addFeeder
  e.eventListeners = {}  -- fn(ev) after each tag was applied (aard.ic)
  e.scopeReadAt = {}     -- scope key -> clock time it was last read and applied
  e.trailingPrompt = false
  e.unverified = unverified.new{ write = o.appendUnverified, clock = e.clock }
  return e
end

---------------------------------------------------------------------------
-- Helpers

function E:defer(fn)
  self.timer(0, fn)
end

-- A callback that runs at most once and never throws into the caller.
local function once(cb)
  local done = false
  return function(...)
    if done or type(cb) ~= "function" then return end
    done = true
    pcall(cb, ...)
  end
end
M.once = once

function E:isBusy()
  if self.job ~= nil or self.toggle:isPending() then return true end
  for _, f in ipairs(self.feeders) do
    if f.isBusy and f.isBusy() then return true end
  end
  return false
end

-- Another line consumer (Session B: aard.eq's compare/invdetails capture and
-- its recorder). f = {
--   observe   = function(line) end,            -- optional: sees every line first
--   wantsLines = function() -> bool,           -- optional
--   feed      = function(line) -> consumed, hide,
--   isBusy    = function() -> bool,            -- hides bare prompts, blocks jobs
-- }
-- Returns a remove function.
function E:addFeeder(f)
  self.feeders[#self.feeders + 1] = f
  return function()
    for i, x in ipairs(self.feeders) do
      if x == f then table.remove(self.feeders, i) return end
    end
  end
end

-- Hold the engine's job slot for another module's read (aard.eq's compare
-- sweep), so no scan, verify or refresh starts in between. Returns the job,
-- or nil and a reason. Give it back with release(job).
function E:claim(kind)
  if self.job then return nil, "busy (" .. self.job.kind .. ")" end
  return self:startJob(kind)
end

function E:release(job, ok, err)
  if job and self.job == job then self:endJob(job, ok, err) end
end

function E:age()
  local at = self.model.verifiedAt or self.model.seededAt
  if not at then return nil end
  return self.clock() - at
end

-- Stale: never seeded, uncertain, or (without invmon events) too old.
function E:isStale()
  local m = self.model
  if not m:isSeeded() then return true, "not scanned yet" end
  if m.uncertain then return true, "uncertain: " .. tostring(m.uncertainWhy) end
  if self.toggle.state ~= "on" and (self:age() or 0) > (tonumber(self.config.modelMaxAgeSec) or 1800) then
    return true, "older than modelMaxAgeSec without invmon events"
  end
  return false
end

---------------------------------------------------------------------------
-- Lines

function E:applyEvent(ev)
  self.lastEventAt = self.clock()
  if self.job then self.job.events[#self.job.events + 1] = ev end
  local note = self.invmon:apply(ev)
  self.log:add("debug", tostring(ev.text) .. " -> " .. tostring(note))
  for _, fn in ipairs(self.eventListeners) do pcall(fn, ev) end
end

-- fn(ev) after each {invmon}/{invitem} tag was applied to the model
-- (Session C: aard.ic's confirmations). Returns a remove function.
function E:onEvent(fn)
  self.eventListeners[#self.eventListeners + 1] = fn
  return function()
    for i, f in ipairs(self.eventListeners) do
      if f == fn then table.remove(self.eventListeners, i) return end
    end
  end
end

-- The key of a read scope in scopeReadAt: "carried", "worn", "keyring",
-- "bag:<id>".
function M.scopeKey(scope)
  if type(scope) == "table" and scope.bag then return "bag:" .. util.idString(scope.bag) end
  return tostring(scope)
end

function E:markRead(scope)
  self.scopeReadAt[M.scopeKey(scope)] = self.clock()
end

-- Our own read has just ended and a mutating command is being sent right
-- after it (the [wear] link, an invclean action): the bare prompt that
-- closes the read is noise between the two, so it is hidden (Session C).
-- Blank lines in between keep the flag; any other line clears it. The last
-- prompt of a read that nothing follows stays on screen (the current prompt).
function E:hideNextPrompt()
  self.trailingPrompt = true
end

-- Feed one incoming line. Returns the screen decision.
function E:feed(line)
  line = string.gsub(tostring(line or ""), "\r$", "")
  local cfg = self.config
  local body, hasPrompt = prompt.strip(line, cfg.promptPattern)
  -- The prompt right after our own read (blank lines in between keep it).
  local trailing = self.trailingPrompt
  self.trailingPrompt = trailing and not hasPrompt and util.trim(body) == ""
  for _, f in ipairs(self.feeders) do
    if f.observe then pcall(f.observe, line) end
  end
  local tags = {}
  local evs = invmon.parse(body)
  pcall(self.unverified.line, self.unverified, line, evs)
  for _, ev in ipairs(evs) do
    if ev.kind ~= "malformed" then tags[#tags + 1] = ev.text end
    self:applyEvent(ev)
  end
  local consumed, hide = false, false
  local reply
  -- Just after our own toggle reply: its blank line and bare prompt go too.
  if self.toggleTail then
    if #evs == 0 and util.trim(body) == "" and not self.log.debug then
      if hasPrompt then self.toggleTail = false end
      return { action = "delete", texts = {} }
    end
    self.toggleTail = false
  end
  if #evs == 0 then
    if self.scanner:wantsLines() then consumed, hide = self.scanner:feed(line) end
    if not consumed then
      for _, f in ipairs(self.feeders) do
        if f.feed and (not f.wantsLines or f.wantsLines()) then
          consumed, hide = f.feed(line)
          if consumed then break end
        end
      end
    end
    if not consumed then reply = self.toggle:feedText(body) end
    if reply == "ours" and not hasPrompt then self.toggleTail = true end
  end
  local d = screen.decide(line, {
    consumed = consumed, hide = hide, tags = tags, ownReply = reply == "ours",
    busy = self:isBusy() or (trailing and #evs == 0 and not consumed),
    debug = self.log.debug, promptPattern = cfg.promptPattern,
  })
  if hasPrompt and self.autoArmed then
    self.autoArmed = false
    self:defer(function() self:autoEnable() end)
  end
  return d
end

---------------------------------------------------------------------------
-- invmon toggle

function E:autoEnable()
  if self.toggle.state == "on" or self.toggle:isPending() then return end
  local others = self.otherPackages() or {}
  if others.invclean then
    -- Session C: the OLD aard-invclean 0.5.0 stops on {invmon}/{invitem}
    -- reply lines, so invmon stays off while it is installed. Nothing is
    -- printed here (the glue's coexistence line says it is installed);
    -- `aard status` shows why. invmonWithInvclean is obsolete and ignored.
    self.invmonSkipped = "the old aard-invclean is installed"
    return
  end
  self:setInvmon("on", nil)
end

function E:setInvmon(want, cb)
  cb = once(cb)
  if want ~= "on" and want ~= "off" then return cb(false, self.toggle.state, "want on or off") end
  if self.toggle.state == want then return cb(true, want, "already " .. want) end
  if want == "on" then self.invmonSkipped = nil end
  self.toggle:set(want, function(ok, state, why) cb(ok, state, why) end)
end

function E:onToggleState(state, why)
  self.log:add("debug", "invmon state " .. tostring(state) .. " (" .. tostring(why) .. ")")
  if state == "noevents" then
    if not self.noEventsWarned then
      self.noEventsWarned = true
      self.say(string.format("invmon did not answer: no-events mode. The inventory model still works "
        .. "but counts as stale after %s; 'aard verify' or 'aard scan' refresh it.",
        util.duration(self.config.modelMaxAgeSec)))
    end
  elseif state == "on" then
    self.noEventsWarned = false
    if self.model:isSeeded() and self.wasOff then
      self.model:setUncertain("invmon was off: events may have been missed")
    end
    self.wasOff = false
  else
    self.wasOff = true
  end
end

---------------------------------------------------------------------------
-- Read jobs

local function idSet(events)
  local s = {}
  for _, ev in ipairs(events or {}) do
    local id = ev.id or (ev.row and ev.row.id)
    if id then s[id] = true end
    if ev.containerId and ev.containerId ~= -1 then s[ev.containerId] = true end
  end
  return s
end

-- Entries for ids that events touched while the read ran are explained.
local function explain(report, events)
  local touched = idSet(events)
  for _, list in ipairs({ report.added or {}, report.removed or {}, report.changed or {} }) do
    for _, e in ipairs(list) do
      if touched[e.id] then e.expected = true end
    end
  end
  report.ok = modelmod.unexpected(report) == 0
  return report
end

function E:replay(events)
  for _, ev in ipairs(events or {}) do self.invmon:apply(ev, { replay = true }) end
end

function E:startJob(kind)
  local job = { kind = kind, events = {} }
  self.job = job
  return job
end

function E:endJob(job, ok, err)
  if self.job == job then self.job = nil end
  self:afterJob(job.kind, ok, err)
end

-- Full scan. cb(ok, errOrResult) exactly once.
function E:scan(cb)
  cb = once(cb)
  if self.job then return cb(false, "busy (" .. self.job.kind .. ")") end
  local job = self:startJob("seed")
  local started, err = self.scanner:seed(function(r)
    if r.status == "ok" then
      self.model:replace{ inventory = r.inventory, worn = r.worn, keys = r.keys, containers = r.containers }
      self:replay(job.events)
      self:markSeed(r)
      self.lastScan = { at = self.clock(), sent = #r.sent }
      self.log:add("debug", "scan done: " .. #r.sent .. " reads")
      cb(true, r)
      self:endJob(job, true)
    else
      local why = r.status .. (#r.errors > 0 and (": " .. table.concat(r.errors, "; ")) or "")
      self.log:add("debug", "scan " .. why .. "; model unchanged")
      cb(false, why)
      self:endJob(job, false, why)
    end
  end)
  if not started then
    if self.job == job then self.job = nil end
    cb(false, err)
  end
end

function E:recordDrift(report, label)
  if report.ok then return end
  self.drifts = self.drifts + 1
  self.lastDrift = { at = self.clock(), label = label, added = #report.added,
    removed = #report.removed, changed = #report.changed }
  if self.appendDrift then
    local n = tonumber(self.config.driftEvents) or 30
    pcall(self.appendDrift, driftlog.format(report, self.invmon:recent(n), self.clock(), label))
  end
end

-- Something that is not a diff but still drift (Session C: an invclean
-- action whose invmon confirmation is missing or wrong). lines: plain text.
function E:noteDrift(label, lines)
  self.drifts = self.drifts + 1
  self.lastDrift = { at = self.clock(), label = label, added = 0, removed = 0, changed = 0 }
  if not self.appendDrift then return end
  local n = tonumber(self.config.driftEvents) or 30
  local out = { string.format("=== %s %s", os.date("%Y-%m-%d %H:%M:%S", math.floor(self.clock())), label) }
  for _, l in ipairs(lines or {}) do out[#out + 1] = "  " .. l end
  local evs = self.invmon:recent(n)
  out[#out + 1] = string.format("  last %d events:", #evs)
  for _, ev in ipairs(evs) do out[#out + 1] = "    " .. invmon.describe(ev) .. "  [" .. tostring(ev.text) .. "]" end
  out[#out + 1] = ""
  pcall(self.appendDrift, table.concat(out, "\n"))
end

-- One `invdata`, diffed with the carried items and applied. A model that was
-- never seeded or is uncertain gets a full rescan instead.
-- cb(report) exactly once: report = { status = "ok"|"failed"|"stopped"|"busy",
--   ok, added, removed, changed, rescanned, error }
function E:verify(cb)
  cb = once(cb)
  if self.job then return cb({ status = "busy", ok = false, error = "busy (" .. self.job.kind .. ")" }) end
  local m = self.model
  local function finish(job, report)
    report.status = "ok"
    explain(report, job.events)
    self:recordDrift(report, report.rescanned and "verify (rescan)" or "verify")
    self.lastVerify = { at = self.clock(), ok = report.ok, rescanned = report.rescanned }
    cb(report)
    self:endJob(job, true)
  end
  local function failed(job, r)
    local why = r.status .. (#(r.errors or {}) > 0 and (": " .. table.concat(r.errors, "; ")) or "")
    cb({ status = r.status == "stopped" and "stopped" or "failed", ok = false, error = why,
      added = {}, removed = {}, changed = {} })
    self:endJob(job, false, why)
  end
  if not m:isSeeded() or m.uncertain then
    local wasSeeded = m:isSeeded()
    local job = self:startJob("verify")
    local started, err = self.scanner:seed(function(r)
      if r.status ~= "ok" then return failed(job, r) end
      local report
      if wasSeeded then
        report = m:diff(r.inventory, "carried")
      else
        report = { added = {}, removed = {}, changed = {}, ok = true }
      end
      report.rescanned = true
      m:replace{ inventory = r.inventory, worn = r.worn, keys = r.keys, containers = r.containers }
      self:replay(job.events)
      self:markSeed(r)
      finish(job, report)
    end)
    if not started then
      if self.job == job then self.job = nil end
      cb({ status = "busy", ok = false, error = err, added = {}, removed = {}, changed = {} })
    end
    return
  end
  local job = self:startJob("verify")
  local started, err = self.scanner:read({ { scope = "carried" } }, function(r)
    if r.status ~= "ok" then return failed(job, r) end
    local report = m:applyScope(r.reads[1].rows, "carried", "invdata")
    self:replay(job.events)
    self:markRead("carried")
    finish(job, report)
  end)
  if not started then
    if self.job == job then self.job = nil end
    cb({ status = "busy", ok = false, error = err, added = {}, removed = {}, changed = {} })
  end
end

-- Re-read some scopes and apply them (aard.eq's cheap refresh before an
-- eqcheck: { "carried", "worn" } = invdata + eqdata). Events during the read
-- are replayed. Differences are not drift here: the caller reads exactly
-- because the model may be behind (no events, uncertain, dirty).
-- cb(ok, errOrTotal) exactly once, total = { added, removed, changed }.
function E:readScopes(scopes, cb)
  cb = once(cb)
  if self.job then return cb(false, "busy (" .. self.job.kind .. ")") end
  local steps = {}
  for i, sc in ipairs(scopes) do steps[i] = { scope = sc } end
  local job = self:startJob("read")
  local started, err = self.scanner:read(steps, function(r)
    if r.status ~= "ok" then
      local why = r.status .. (#(r.errors or {}) > 0 and (": " .. table.concat(r.errors, "; ")) or "")
      self:endJob(job, false, why)
      return cb(false, why, r)
    end
    local total = { added = {}, removed = {}, changed = {}, sent = r.sent }
    for _, rd in ipairs(r.reads) do
      local src = (rd.scope == "worn" and "eqdata") or (rd.scope == "keyring" and "keyring") or "invdata"
      local rep = self.model:applyScope(rd.rows, rd.scope, src)
      self:markRead(rd.scope)
      for _, k in ipairs({ "added", "removed", "changed" }) do
        for _, e in ipairs(rep[k]) do total[k][#total[k] + 1] = e end
      end
    end
    self:replay(job.events)
    self.log:add("debug", string.format("read %d scopes: +%d -%d ~%d", #r.reads,
      #total.added, #total.removed, #total.changed))
    -- The job slot is free before the caller goes on (aard.eq claims it
    -- next for its compare sweep).
    self:endJob(job, true)
    cb(true, total)
  end)
  if not started then
    if self.job == job then self.job = nil end
    cb(false, err or "busy")
  end
end

function E:markSeed(r)
  for _, sc in ipairs({ "carried", "worn", "keyring" }) do self:markRead(sc) end
  for bagId in pairs(r.containers or {}) do self:markRead({ bag = bagId }) end
end

-- Session C: invclean's verify before a mutating action. Re-read `scopes`
-- (normally ONE: "carried" = invdata, or { bag = id } = invdata <bag>),
-- apply them to the model, and report what differed. Entries for ids an
-- event touched during the read, dirty items, and opts.expected[id] (ids
-- our own actions changed) are `expected`. Unexpected entries go to
-- drift.log when opts.drift (label opts.label).
-- cb(report) exactly once: report = { status = "ok"|"failed"|"stopped"|"busy",
--   ok, added, removed, changed, sent, error }
function E:verifyScopes(scopes, opts, cb)
  cb = once(cb)
  opts = opts or {}
  if self.job then return cb({ status = "busy", ok = false, error = "busy (" .. self.job.kind .. ")",
    added = {}, removed = {}, changed = {}, sent = {} }) end
  local steps = {}
  for i, sc in ipairs(scopes) do steps[i] = { scope = sc } end
  local job = self:startJob("verify")
  local started, err = self.scanner:read(steps, function(r)
    if r.status ~= "ok" then
      local why = r.status .. (#(r.errors or {}) > 0 and (": " .. table.concat(r.errors, "; ")) or "")
      self:endJob(job, false, why)
      return cb({ status = r.status == "stopped" and "stopped" or "failed", ok = false, error = why,
        added = {}, removed = {}, changed = {}, sent = r.sent or {} })
    end
    local total = { added = {}, removed = {}, changed = {}, sent = r.sent }
    for _, rd in ipairs(r.reads) do
      local src = (rd.scope == "worn" and "eqdata") or (rd.scope == "keyring" and "keyring") or "invdata"
      local rep = self.model:applyScope(rd.rows, rd.scope, src)
      self:markRead(rd.scope)
      for _, k in ipairs({ "added", "removed", "changed" }) do
        for _, e in ipairs(rep[k]) do total[k][#total[k] + 1] = e end
      end
    end
    self:replay(job.events)
    explain(total, job.events)
    for _, list in ipairs({ total.added, total.removed, total.changed }) do
      for _, e in ipairs(list) do
        if opts.expected and opts.expected[e.id] then e.expected = true end
      end
    end
    total.ok = modelmod.unexpected(total) == 0
    total.status = "ok"
    if opts.drift then self:recordDrift(total, opts.label or "verify") end
    self:endJob(job, true)
    cb(total)
  end)
  if not started then
    if self.job == job then self.job = nil end
    cb({ status = "busy", ok = false, error = err or "busy", added = {}, removed = {}, changed = {}, sent = {} })
  end
end

-- Dirty items are re-read where they are (autoRefresh).
function E:requestRefresh(reason)
  self.log:add("debug", "refresh requested: " .. tostring(reason))
  if not self.config.autoRefresh or not self.model:isSeeded() then return end
  if self.refreshHandle ~= nil then return end
  local delay = tonumber(self.config.refreshDelaySec) or 3
  local entry = {}
  self.refreshHandle = entry
  entry.h = self.timer(delay, function()
    if self.refreshHandle ~= entry then return end
    self.refreshHandle = nil
    self:refresh()
  end)
end

function E:cancelRefresh()
  local entry = self.refreshHandle
  self.refreshHandle = nil
  if entry and entry.h ~= nil and self.cancelTimerFn then pcall(self.cancelTimerFn, entry.h) end
end

function E:refresh(cb)
  cb = once(cb)
  if self.job or self.toggle:isPending() then
    self:requestRefresh("busy, later")
    return cb(false, "busy")
  end
  local scopes, seen = {}, {}
  local function add(key, scope)
    if not seen[key] then seen[key] = true; scopes[#scopes + 1] = { scope = scope } end
  end
  for _, it in ipairs(self.model:dirtyItems()) do
    local loc = modelmod.location(it)
    if loc == "bag" then add("bag" .. util.idString(it.containerId), { bag = it.containerId })
    else add(loc, loc) end
  end
  if #scopes == 0 then
    self.model.needsRefresh = false
    return cb(true, "nothing dirty")
  end
  local job = self:startJob("refresh")
  local started = self.scanner:read(scopes, function(r)
    if r.status ~= "ok" then
      cb(false, r.status)
      return self:endJob(job, false, r.status)
    end
    local total = { added = {}, removed = {}, changed = {} }
    for _, rd in ipairs(r.reads) do
      local src = (rd.scope == "worn" and "eqdata") or (rd.scope == "keyring" and "keyring") or "invdata"
      local rep = self.model:applyScope(rd.rows, rd.scope, src)
      for _, k in ipairs({ "added", "removed", "changed" }) do
        for _, e in ipairs(rep[k]) do total[k][#total[k] + 1] = e end
      end
    end
    self:replay(job.events)
    explain(total, job.events)
    self:recordDrift(total, "refresh")
    cb(true, total)
    self:endJob(job, true)
  end)
  if not started then
    if self.job == job then self.job = nil end
    cb(false, "busy")
  end
end

function E:afterJob(kind, ok, err)
  if #self.waiters > 0 then
    local stale = self:isStale()
    if not stale then
      self:fireWaiters(true)
    elseif kind == "seed" and not ok then
      self:fireWaiters(false, err or "scan failed")
    elseif not self.job then
      self:scan(function() end)
    end
  end
  if self.model.needsRefresh and not self.job then self:requestRefresh("after " .. kind) end
end

function E:fireWaiters(ok, err)
  local ws = self.waiters
  self.waiters = {}
  for _, w in ipairs(ws) do w(ok, err) end
end

-- Make sure the model is seeded and not stale. cb(ok, err) exactly once,
-- never synchronously.
function E:ensure(cb)
  cb = once(cb)
  if not self.job and not self:isStale() then
    return self:defer(function() cb(true) end)
  end
  self.waiters[#self.waiters + 1] = cb
  if not self.job then
    self:scan(function() end)
  end
end

function E:stop()
  local stopped = false
  if self.scanner:isRunning() then stopped = self.scanner:stop() or stopped end
  if self.toggle:isPending() then
    self.toggle:finish(false, "stopped")
    stopped = true
  end
  self:cancelRefresh()
  if #self.waiters > 0 then self:fireWaiters(false, "stopped") end
  return stopped
end

function E:setCharLevel(level)
  return self.model:setCharLevel(level)
end

-- The connection dropped: the toggle state is unknown again, events may be
-- missed until it is back.
function E:disconnected()
  self:stop()
  self.toggle:reset()
  self.autoArmed = self.config.autoInvmon and true or false
  if self.model:isSeeded() then self.model:setUncertain("disconnected") end
end

function E:shutdown()
  pcall(function() self.unverified:flush() end)
  pcall(function() self:stop() end)
  pcall(function() self.invmon:shutdown() end)
  self:cancelRefresh()
end

---------------------------------------------------------------------------
-- Status

function E:status()
  local m = self.model
  local stale, why = self:isStale()
  return {
    seeded = m:isSeeded(),
    age = self:age(),
    counts = m:counts(),
    invmon = self.toggle.state,
    invmonPending = self.toggle:isPending(),
    invmonSkipped = self.invmonSkipped,
    eventsApplied = self.invmon.applied,
    drifts = self.drifts,
    lastDrift = self.lastDrift,
    lastVerify = self.lastVerify,
    uncertain = m.uncertain,
    uncertainWhy = m.uncertainWhy,
    needsRefresh = m.needsRefresh,
    generation = m.generation,
    gearGeneration = m.gearGeneration,
    charLevel = m.charLevel,
    stale = stale,
    staleWhy = why,
    job = self.job and self.job.kind or nil,
    vault = (function() local n = 0 for _ in pairs(m.vault) do n = n + 1 end return n end)(),
  }
end

return M
