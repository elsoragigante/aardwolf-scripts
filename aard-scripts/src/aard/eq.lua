-- aard.eq: eqcheck on the inventory model (Session B). Lua 5.1, no Mudlet
-- APIs: the glue injects the gate, timers, the clock and output.
--
-- The features of aard-inveq 0.5.1 (eqcheck, eqcheck deep, the report, the
-- [wear] links, the level-up reminder, the recorder, the inveq.api contract)
-- run here on top of aard.engine's model:
--
--   1. The model. Carried and worn items come from it. When it cannot be
--      trusted (never scanned: a full scan; invmon events off, the model
--      uncertain, or dirty items carried/worn, unless invdata + eqdata were
--      applied within eqFreshSec) an eqcheck starts with a CHEAP REFRESH:
--      one invdata and one eqdata, applied with the model's diff machinery.
--   2. The analysis cache, keyed by (gearGeneration, character level, the
--      settings that change results). Served with zero commands while the
--      key is unchanged and it is younger than eqAnalysisMaxAgeSec, never
--      when the model is uncertain or dirty (the refresh comes first).
--   3. The compare sweep (aard.eq_scan): the server applies the wearability
--      rules, so `compare <slot> wearable` stays. The `wearable` table is
--      cached for the session (cleared by eqcheck fresh, a settings change,
--      a disconnect); each slot's compare is cached by (slot,
--      gearGeneration, level, settings).
--   4. analysis + report: aard.eq_analyze / aard.eq_report, unchanged from
--      aard-inveq, fed the same scan result shape (eqdata/invdata built
--      from the model).
--
--   local q = eq.new{ engine, config, clock, timer, cancelTimer,
--                     send = gate,                  -- gate(cmd [, "wear"])
--                     say = function(text) end,     -- one line, later
--                     print = function(lines) end,  -- colored report lines
--                     characterLevel = function() -> level, source,
--                     writeRecording = function(fileName, text) -> path or nil, err,
--                     now = os.time }
--   q:eqcheck(args)        "" | "deep" | "fresh"   (the eqcheck alias)
--   q:run(opts, onDone)    the pipeline without output (inveq.api)
--   q:wearClick(n)         a [wear] link was clicked
--   q:record(cmd) / q:stop() / q:isBusy()
local util = require("aard.util")
local sender = require("aard.sender")
local modelmod = require("aard.model")
local eqscan = require("aard.eq_scan")
local analyze = require("aard.eq_analyze")
local report = require("aard.eq_report")
local deepmod = require("aard.eq_deep")
local levelwatch = require("aard.eq_levelwatch")
local recorder = require("aard.eq_recorder")
local eqapi = require("aard.eq_api")

local M = {}

local Q = {}
Q.__index = Q

-- Settings that change the analysis (part of every cache key).
M.RESULT_KEYS = { "minDiff", "maxPerSlot", "maxEmpty", "ignoreSlots", "ignoreEmptySlots",
  "secondNeedsNoShield", "ignore", "characterLevel" }

M.CACHED_LINE = "(using data from %s ago; eqcheck fresh to rescan)"

local function once(cb)
  local done = false
  return function(...)
    if done or type(cb) ~= "function" then return end
    done = true
    pcall(cb, ...)
  end
end

function M.new(o)
  local q = setmetatable({}, Q)
  q.engine = assert(o.engine, "eq.new: engine is required")
  q.config = assert(o.config, "eq.new: config is required")
  q.clock = o.clock or os.time
  q.timer = assert(o.timer, "eq.new: timer is required")
  q.cancelTimerFn = o.cancelTimer
  q.send = assert(o.send, "eq.new: send is required")
  q.say = o.say or function() end
  q.print = o.print or function() end
  q.characterLevelFn = o.characterLevel
  q.writeRecording = o.writeRecording
  q.now = o.now or os.time
  q.scanner = eqscan.new{ send = function(cmd) return q.send(cmd) end, timer = q.timer,
    cancelTimer = q.cancelTimerFn, clock = q.clock, config = q.config,
    onEvent = function(kind, text)
      q.engine.log:add(kind == "refused" and "warn" or "debug", "eq " .. kind .. ": " .. text)
    end }
  q.deep = deepmod.new{ scanner = q.scanner, config = q.config }
  q.levelWatch = levelwatch.new()
  q.running = nil          -- the pipeline in progress: { stopped = bool }
  q.recording = nil
  q.wearableCache = nil    -- { wearable, key }
  q.compareCache = {}      -- slot -> { key, at, parsed }
  q.analysisCache = nil    -- { key, at, analysis, scanResult, gearGeneration, level, serial }
  q.current = nil          -- the analysis last shown or returned
  q.serial = 0
  q.links = {}             -- [wear] links: n -> { cmd, id, gearGeneration, level, serial }
  q.lastReadAt = nil       -- invdata + eqdata were last applied (cheap refresh)
  q.stats = { sweeps = 0, cacheHits = 0, refreshes = 0 }
  q.removeFeeder = q.engine:addFeeder{
    observe = function(line) q:observe(line) end,
    wantsLines = function() return q.scanner:wantsLines() end,
    feed = function(line) return q.scanner:feed(line) end,
    isBusy = function() return q:isBusy() end,
  }
  q.unsubscribe = q.engine.model:onChange(function(_, _, info)
    if info and info.gear then q:gearChanged() end
  end)
  q.api = eqapi.new{
    isBusy = function() return q:isBusy() or q.engine:isBusy() end,
    run = function(onDone) return q:run({ mode = "normal" }, onDone) end,
    stop = function() q:stop() end,
    timer = q.timer, cancelTimer = q.cancelTimerFn, clock = q.clock, now = q.now,
  }
  return q
end

---------------------------------------------------------------------------
-- State

function Q:isBusy()
  return self.running ~= nil or self.scanner:isRunning()
    or (self.recording ~= nil and self.recording:isActive())
end

function Q:model() return self.engine.model end

-- Level used for the cache keys and the link check.
function Q:level()
  local m = self:model()
  if m.charLevel then return m.charLevel end
  return tonumber(self.config.characterLevel)
end

-- Level for eqcheck deep: GMCP, else config.characterLevel. level, source.
function Q:characterLevel()
  if self.characterLevelFn then
    local ok, level, source = pcall(self.characterLevelFn)
    if ok and tonumber(level) then return tonumber(level), source end
  end
  if self:model().charLevel then return self:model().charLevel, "gmcp.char.status.level" end
  if tonumber(self.config.characterLevel) then
    return tonumber(self.config.characterLevel), "config.characterLevel"
  end
  return nil, "unknown"
end

local function keyPart(v)
  if type(v) == "table" then
    local parts = {}
    for i, x in ipairs(v) do parts[i] = tostring(x) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return tostring(v)
end

function Q:configKey()
  local parts = {}
  for i, k in ipairs(M.RESULT_KEYS) do parts[i] = k .. "=" .. keyPart(self.config[k]) end
  return table.concat(parts, ";")
end

function Q:analysisKey()
  return string.format("g%d|L%s|%s", self:model().gearGeneration, tostring(self:level()), self:configKey())
end

function Q:compareKey(slot)
  return slot .. "|" .. self:analysisKey()
end

-- The model changed gear: every key would differ now; drop them at once.
function Q:gearChanged()
  self.analysisCache = nil
  self.compareCache = {}
end

-- eqcheck fresh / a reconnect: forget everything, the wearable table too.
function Q:clearCaches()
  self.analysisCache = nil
  self.compareCache = {}
  self.wearableCache = nil
end

-- A new connection: the character may be another one.
function Q:connected()
  self.levelWatch:reset()
  self:clearCaches()
end

local function dirtyCarriedOrWorn(m)
  for _, it in ipairs(m:dirtyItems()) do
    local loc = modelmod.location(it)
    if loc == "carried" or loc == "worn" then return true end
  end
  return false
end

-- What the model needs before an eqcheck: "seed" (never scanned: a full
-- scan), "refresh" (invdata + eqdata) or "ok", and why.
function Q:modelNeeds()
  local e, m = self.engine, self:model()
  if not m:isSeeded() then return "seed", "not scanned yet" end
  if m.uncertain then return "refresh", "uncertain: " .. tostring(m.uncertainWhy) end
  if dirtyCarriedOrWorn(m) then return "refresh", "dirty items" end
  local at = math.max(self.lastReadAt or 0, m.seededAt or 0)
  if self.clock() - at <= (tonumber(self.config.eqFreshSec) or 10) then return "ok", "just read" end
  if e.toggle.state == "on" then return "ok", "invmon events" end
  return "refresh", "no invmon events"
end

---------------------------------------------------------------------------
-- The model as aard-inveq's scan result (eqdata / invdata parsed tables).

local function row(it, now, m)
  local left = m:timeLeft(it, now)
  return { id = it.id, flags = it.flagString, rawName = it.rawName, name = it.name,
    level = it.level, type = it.type, unique = it.unique, wearloc = it.wearloc, timer = left }
end

function Q:views(w)
  local m, now = self:model(), self.clock()
  local inv = { items = {}, bySlot = {}, unmapped = {} }
  for _, it in ipairs(m:carried()) do inv.items[#inv.items + 1] = row(it, now, m) end
  local eqd = { items = {}, bySlot = {}, unmapped = {} }
  for _, it in ipairs(m:worn()) do
    local r = row(it, now, m)
    r.slot = w and w.byNum[it.wearloc] or nil
    if r.slot then
      eqd.items[#eqd.items + 1] = r
      eqd.bySlot[r.slot] = r
    else
      eqd.unmapped[#eqd.unmapped + 1] = r
    end
  end
  return eqd, inv
end

-- Occupied slots to compare, in wearable order, minus config.ignore.
function Q:slotsFor(w)
  local skip = {}
  for _, s in ipairs(type(self.config.ignore) == "table" and self.config.ignore or {}) do skip[s] = true end
  local worn = {}
  for _, it in ipairs(self:model():worn()) do
    local slot = w.byNum[it.wearloc]
    if slot then worn[slot] = true end
  end
  local out = {}
  for _, slot in ipairs(w.order) do
    if worn[slot] and not skip[slot] then out[#out + 1] = slot end
  end
  return out
end

---------------------------------------------------------------------------
-- The pipeline: model -> cache -> sweep -> analysis.
--
-- opts.mode: "normal" (caches allowed), "fresh" (every cache dropped first),
-- "sweep" (inveq scan: compares re-sent, the wearable table kept unless
-- opts.refresh). onDone(outcome) exactly once:
--   outcome = { status = "ok"|"failed"|"stopped"|"busy", error, errors,
--               scanResult, analysis, cached = bool, age, sent = { cmds } }
-- Returns true, or false and why (nothing started; onDone already ran).
function Q:run(opts, onDone)
  opts = opts or {}
  onDone = once(onDone)
  if self:isBusy() then
    onDone({ status = "busy", error = "a scan is already running", errors = {} })
    return false, "a scan is already running"
  end
  if self.engine.job then
    local why = "busy (" .. self.engine.job.kind .. ")"
    onDone({ status = "busy", error = why, errors = {} })
    return false, why
  end
  local run = { stopped = false, sent = {} }
  self.running = run
  local function finish(outcome)
    if self.running == run then self.running = nil end
    outcome.sent = run.sent
    onDone(outcome)
  end
  local function failed(why, errs)
    local stopped = run.stopped or string.find(tostring(why), "stopped", 1, true) ~= nil
    finish({ status = stopped and "stopped" or "failed", error = why, errors = errs or { why } })
  end

  local needs = self:modelNeeds()
  local function afterModel()
    if run.stopped then return failed("stopped") end
    if opts.mode == "fresh" then self:clearCaches() end
    if opts.mode == "sweep" and opts.refresh then self.wearableCache = nil end
    local key = self:analysisKey()
    local c = self.analysisCache
    local maxAge = tonumber(self.config.eqAnalysisMaxAgeSec) or 600
    if opts.mode == "normal" and c and c.key == key and self.clock() - c.at < maxAge then
      self.stats.cacheHits = self.stats.cacheHits + 1
      self.current = c
      return finish({ status = "ok", scanResult = c.scanResult, analysis = c.analysis, cached = true,
        age = self.clock() - c.at, errors = {} })
    end
    self:sweep(run, opts, key, finish)
  end

  if needs == "seed" then
    self.engine:ensure(function(ok, err)
      if not ok then return failed("scan " .. tostring(err), { tostring(err) }) end
      self.lastReadAt = self.clock()
      afterModel()
    end)
  elseif needs == "refresh" then
    self.stats.refreshes = self.stats.refreshes + 1
    self.engine:readScopes({ "carried", "worn" }, function(ok, total, r)
      if not ok then return failed(tostring(total), r and r.errors or { tostring(total) }) end
      for _, cmd in ipairs(total.sent or {}) do run.sent[#run.sent + 1] = cmd end
      self.lastReadAt = self.clock()
      afterModel()
    end)
  else
    -- Never synchronously: callers (the API) expect a later callback.
    self.timer(0, afterModel)
  end
  return true
end

function Q:sweep(run, opts, key, finish)
  local gen0 = self:model().gearGeneration
  local job, why = self.engine:claim("eqcheck")
  if not job then
    if self.running == run then self.running = nil end
    return finish({ status = "busy", error = why, errors = {} })
  end
  local wc = self.wearableCache
  local ckey = self:configKey()
  local useWearable = wc and wc.key == ckey and wc.wearable or nil
  local maxAge = tonumber(self.config.eqAnalysisMaxAgeSec) or 600
  self.stats.sweeps = self.stats.sweeps + 1
  local started, err = self.scanner:sweep({
    wearable = useWearable,
    slotsFor = function(w) return self:slotsFor(w) end,
    cached = function(slot)
      if opts.mode ~= "normal" then return nil end
      local hit = self.compareCache[slot]
      if hit and hit.key == self:compareKey(slot) and self.clock() - hit.at < maxAge then return hit.parsed end
      return nil
    end,
  }, function(r)
    self.engine:release(job, r.status == "ok")
    for _, cmd in ipairs(r.sent or {}) do run.sent[#run.sent + 1] = cmd end
    if r.status ~= "ok" then
      if self.running == run then self.running = nil end
      return finish({ status = r.status == "stopped" and "stopped" or "failed",
        error = r.status, errors = r.errors or {} })
    end
    self.wearableCache = { wearable = r.wearable, key = ckey }
    local eqd, inv = self:views(r.wearable)
    local scanResult = { status = "ok", wearable = r.wearable, wearableCached = r.wearableCached,
      eqdata = eqd, invdata = inv, slots = r.slots, compares = r.compares, errors = r.errors,
      fromCache = r.fromCache }
    local sameGear = self:model().gearGeneration == gen0
    if sameGear then
      for _, slot in ipairs(r.slots) do
        local c = r.compares[slot]
        if c and not r.fromCache[slot] and (c.status == "ok" or c.status == "none" or c.status == "empty") then
          self.compareCache[slot] = { key = self:compareKey(slot), at = self.clock(), parsed = c }
        end
      end
    end
    local ok, analysis = pcall(analyze.analyze, scanResult, self.config)
    if not ok then
      if self.running == run then self.running = nil end
      return finish({ status = "failed", error = "internal error: " .. tostring(analysis),
        errors = { tostring(analysis) } })
    end
    self.serial = self.serial + 1
    local entry = { key = key, at = self.clock(), analysis = analysis, scanResult = scanResult,
      gearGeneration = gen0, level = self:level(), serial = self.serial }
    if sameGear and #r.errors == 0 then self.analysisCache = entry end
    self.current = sameGear and entry or nil
    self.api:remember(analysis, r.errors)
    finish({ status = "ok", scanResult = scanResult, analysis = analysis, cached = false, errors = r.errors })
  end)
  if not started then
    self.engine:release(job, false)
    if self.running == run then self.running = nil end
    finish({ status = "busy", error = err, errors = {} })
  end
end

---------------------------------------------------------------------------
-- Commands

-- Register the report's [wear] links (only upgrades have one, as in
-- aard-inveq) so a click can be checked against the analysis it came from.
function Q:registerLinks(lines, entry)
  self.links = {}
  local ups = (entry and entry.analysis and entry.analysis.upgrades) or {}
  local i = 0
  for _, segs in ipairs(lines) do
    for _, sg in ipairs(segs) do
      if sg.link then
        i = i + 1
        local u = ups[i]
        self.links[i] = { cmd = sg.link, id = u and u.item.id, slot = u and u.slot, paired = u and u.paired,
          gearGeneration = entry and entry.gearGeneration, level = entry and entry.level,
          serial = entry and entry.serial }
        sg.linkId = i
      end
    end
  end
end

function Q:printReport(outcome, deepResult)
  local lines = report.build(outcome.analysis, outcome.scanResult, deepResult, self.config)
  local entry = self.current
  if entry and entry.analysis ~= outcome.analysis then entry = nil end
  self:registerLinks(lines, entry)
  self.lastReport = lines
  if outcome.cached then
    self.print({ { { text = string.format(M.CACHED_LINE, util.duration(outcome.age or 0)), color = "dim_grey" } } })
  end
  self.print(lines)
end

-- The eqcheck alias. args: "" | "deep" | "fresh".
function Q:eqcheck(args)
  args = string.lower(util.trim(args or ""))
  if args ~= "" and args ~= "deep" and args ~= "fresh" then
    self.say("usage: eqcheck [deep|fresh]", true)
    return
  end
  if self.recording and self.recording:isActive() then
    self.say("busy: a recording is running (aard stop)", true)
    return
  end
  local wantDeep = args == "deep"
  local willScan = args == "fresh" or self:modelNeeds() ~= "ok" or not self:cacheValid()
  local started = false
  local ok, why = self:run({ mode = args == "fresh" and "fresh" or "normal" }, function(outcome)
    self.lastOutcome = outcome
    if outcome.status == "busy" then
      if started then self.say("eqcheck: " .. tostring(outcome.error)) end
      return
    end
    if outcome.status ~= "ok" then
      self.say("eqcheck: scan " .. tostring(outcome.status))
      for _, e in ipairs(outcome.errors or {}) do self.say("error: " .. e) end
      return
    end
    self.lastScan = outcome.scanResult
    self.lastAnalysis = outcome.analysis
    self.lastDeep = nil
    local analysis = outcome.analysis
    if not (wantDeep and #analysis.unchecked > 0) then
      return self:printReport(outcome, nil)
    end
    self:runDeep(outcome)
  end)
  started = ok
  if ok then
    -- A cache hit prints only the dim line and the report.
    if willScan then self.say(wantDeep and "eqcheck deep: scanning" or "eqcheck: scanning", true) end
  else
    self.say(why, true)
  end
end

-- Whether the next normal run would be served from the analysis cache.
function Q:cacheValid()
  local c = self.analysisCache
  local maxAge = tonumber(self.config.eqAnalysisMaxAgeSec) or 600
  return c ~= nil and c.key == self:analysisKey() and self.clock() - c.at < maxAge
end

function Q:runDeep(outcome)
  local analysis = outcome.analysis
  local level = self:characterLevel()
  local _, inv = self:views(outcome.scanResult.wearable)
  local job = self.engine:claim("eqcheck deep")
  if not job then
    self.say("eqcheck deep: busy")
    return self:printReport(outcome, nil)
  end
  -- When every item is in the invdetails cache, the lookups finish inside
  -- deep:run; the "looking up" line must still come before the report
  -- (seen in Mudlet, 0.2.1: it came after; aard-inveq had the same order).
  local announced, early = false, nil
  local function done(deepResult)
    self.engine:release(job, deepResult.status == "ok")
    self.lastDeep = deepResult
    if deepResult.status == "stopped" then
      self.say("eqcheck deep: stopped")
      return
    end
    self:printReport(outcome, deepResult)
  end
  local started, err = self.deep:run({
    unchecked = analysis.unchecked,
    invdata = inv,
    level = level,
    onProgress = function(n, total)
      self.say(string.format("eqcheck deep: %d of %d items", n, total))
    end,
  }, function(deepResult)
    if announced then return done(deepResult) end
    early = deepResult
  end)
  if started then
    self.say(string.format("eqcheck deep: looking up %d carried items for %s",
      #deepmod.itemsToCheck(inv, self.config.deepTypes),
      table.concat(analyze.uncheckedSlots(analysis), ", ")))
    announced = true
    if early then done(early) end
  else
    self.engine:release(job, false)
    self.say("eqcheck deep: " .. tostring(err))
    self:printReport(outcome, nil)
  end
end

-- inveq scan [refresh]: the sweep, one line per slot (report.summary).
function Q:scanCommand(refresh)
  if self.recording and self.recording:isActive() then
    self.say("busy: a recording is running (aard stop)", true)
    return
  end
  local ok, why = self:run({ mode = "sweep", refresh = refresh }, function(outcome)
    if outcome.status == "busy" then return end
    local r = outcome.scanResult or { status = outcome.status, errors = outcome.errors, slots = {}, compares = {} }
    r.status = outcome.status
    self.lastScan = r
    for _, text in ipairs(report.summary(r)) do self.say(text) end
  end)
  if ok then self.say("scan started", true) else self.say(why, true) end
end

-- Stop whatever eq runs (the pipeline, the sweep, deep, a recording).
function Q:stop()
  local any = false
  if self.recording and self.recording:isActive() then
    self.recording:cancel()
    self:finishRecording()
    any = true
  end
  if self.running then
    self.running.stopped = true
    any = true
  end
  if self.scanner:stop() then any = true end
  if self.running and self.engine:isBusy() then
    self.engine:stop()
  end
  return any
end

---------------------------------------------------------------------------
-- The [wear] link (the package's one mutating command; see aard.sender).

-- Why link `l` may not be sent now, or nil. Called after a verify.
function Q:wearRefusal(l)
  local m = self:model()
  if not l or not l.id or not l.cmd then return "this link is out of date; run eqcheck again" end
  if l.level ~= self:level() then return "your level changed since that eqcheck; run eqcheck again" end
  local it = m:get(l.id)
  if not it or modelmod.location(it) ~= "carried" then
    return "you no longer carry " .. util.idString(l.id) .. "; run eqcheck again"
  end
  local cur = self.current
  if not cur or cur.gearGeneration ~= m.gearGeneration or l.gearGeneration ~= m.gearGeneration then
    return "your gear changed since that eqcheck; run eqcheck again"
  end
  local up, empty = eqapi.candidates(cur.analysis)
  local found = false
  for _, list in ipairs({ up, empty }) do
    for _, e in ipairs(list) do if e.id == l.id then found = true end end
  end
  if not found then return util.idString(l.id) .. " is no longer a candidate; run eqcheck again" end
  if sender.wearCommand(l.id, l.paired and l.slot or nil) ~= l.cmd then
    return "unexpected link command"
  end
  return nil
end

-- A click on link n: re-read the inventory (verify), check, then send.
-- done(sentCmd or nil, refusal) for tests.
function Q:wearClick(n, done)
  done = once(done)
  local l = self.links[tonumber(n) or -1]
  local function refuse(why)
    self.say("[wear] not sent: " .. why)
    done(nil, why)
  end
  if not l then return refuse("this link is out of date; run eqcheck again") end
  if self:isBusy() or self.engine:isBusy() then return refuse("busy (a scan is running); click again when it is done") end
  self.engine:verify(function(rep)
    if rep.status ~= "ok" then return refuse("could not re-read the inventory (" .. tostring(rep.error) .. ")") end
    local why = self:wearRefusal(l)
    if why then return refuse(why) end
    -- The prompt closing the re-read is noise before the wear reply (0.3.0).
    self.engine:hideNextPrompt()
    if self.send(l.cmd, "wear") == false then return refuse("the command was refused") end
    done(l.cmd)
  end)
end

---------------------------------------------------------------------------
-- Level-up reminder

-- A GMCP level arrived. Returns the reminder text or nil.
function Q:onLevel(level)
  local text = self.levelWatch:update(level)
  if text and self.config.levelHint then return text end
  return nil
end

---------------------------------------------------------------------------
-- Recorder (aard record <cmd>): read-only commands only.

function Q:observe(line)
  local rec = self.recording
  if rec and rec:isActive() and rec:feed(line) then self:finishRecording() end
end

function Q:tickRecording()
  local rec = self.recording
  if rec and rec:isActive() and rec:tick(self.clock()) then self:finishRecording() end
end

function Q:record(command)
  command = util.trim(command or "")
  if command == "" then return self.say("usage: aard record <command>", true) end
  if not sender.isAllowed(command) or command == "invmon" then
    return self.say("record: only read-only commands can be recorded (invdata, eqdata, keyring data, "
      .. "wearable, compare <slot> wearable, invdetails <id>); type other commands yourself and copy "
      .. "the output from the console", true)
  end
  if self:isBusy() or self.engine:isBusy() then
    return self.say("busy: a scan or recording is running (aard stop)", true)
  end
  local rec = recorder.new{ clock = self.clock, idle = self.config.recordIdle, max = self.config.recordMax,
    promptPattern = self.config.promptPattern }
  self.recording = rec
  rec:start(command)
  self.say("recording: " .. command, true)
  local function tick()
    if self.recording ~= rec or not rec:isActive() then return end
    self:tickRecording()
    if self.recording == rec and rec:isActive() then rec.timerHandle = self.timer(0.25, tick) end
  end
  rec.timerHandle = self.timer(0.25, tick)
  if self.send(command) == false then
    rec:cancel()
    self:finishRecording()
  end
end

function Q:finishRecording()
  local rec = self.recording
  if not rec then return end
  self.recording = nil
  if rec.timerHandle ~= nil and self.cancelTimerFn then pcall(self.cancelTimerFn, rec.timerHandle) end
  if #rec.lines == 0 then
    self.say("record: no output captured (" .. rec.status .. ")")
    return
  end
  if not self.writeRecording then return self.say("record: nowhere to write") end
  local name = recorder.fileName(os.date("%Y%m%d-%H%M%S"), rec.command)
  local path, err = self.writeRecording(name, rec:text())
  if not path then
    self.say("record: could not write " .. name .. ": " .. tostring(err))
    return
  end
  self.say(string.format("record: %d line%s (%s) saved to %s", #rec.lines,
    #rec.lines == 1 and "" or "s", rec.status, path))
end

function Q:shutdown()
  pcall(function() self:stop() end)
  pcall(function() self.api:shutdown() end)
  pcall(self.removeFeeder)
  pcall(self.unsubscribe)
end

return M
