-- aard.eq_scan: the compare sweep of eqcheck and the job machinery that
-- eqcheck deep's invdetails lookups share with it. Lua 5.1, no Mudlet APIs:
-- the transport is injected. Ported from aard-inveq 0.5.1 (inveq.scan).
--
-- What changed from inveq.scan: eqdata and invdata are no longer read here.
-- The inventory model (aard.model) holds carried and worn items; aard.eq
-- refreshes it first when it cannot be trusted. The sweep only sends what the
-- server must answer itself (it applies the wearability rules):
--   1. wearable                    (unless the caller passes a cached table)
--   2. compare <slot> wearable     for each occupied slot, in wearable order
--                                  (unless the caller has it cached)
--
--   local s = eqscan.new{ send, timer, cancelTimer, clock, config, onEvent }
--   s:feed(line) -> consumed, hide
--   s:sweep({ wearable = w or nil,
--             slotsFor = function(wearable) -> { "head", ... },
--             cached = function(slot) -> parsed compare or nil }, onDone)
--   s:startJob(result, onDone) / s:request(run, kind, cmd, cb) / s:finishJob(run, status)
--   s:stop()
--
-- sweep result = {
--   status = "ok" | "failed" | "stopped",
--   wearable, wearableCached,
--   slots    = { "head", ... },          -- the occupied slots compared
--   compares = { slot -> parsed (aard.eq_compare) or { status = "timeout", candidates = {} } },
--   fromCache = { slot -> true },        -- compares not sent this time
--   errors   = { "compare head: timeout", ... },
--   sent     = { commands },
-- }
-- Only one command is in flight at a time, at least config.sendDelay apart.
local capture = require("aard.eq_capture")
local sender = require("aard.sender")
local defaults = require("aard.eq_defaults")

local M = {}

local Scanner = {}
Scanner.__index = Scanner

function M.new(opts)
  local s = setmetatable({}, Scanner)
  s.send = assert(opts.send, "eq_scan.new: send is required")
  s.timer = assert(opts.timer, "eq_scan.new: timer is required")
  s.cancelTimerFn = opts.cancelTimer
  s.clock = opts.clock or os.time
  s.config = opts.config or defaults
  s.onEvent = opts.onEvent
  s.capture = opts.capture or capture.new{
    clock = s.clock,
    promptPattern = s.config.promptPattern,
    timeout = s.config.timeout,
  }
  s.timers = {}
  s.run = nil
  s.lastSend = nil
  s.refused = {}
  return s
end

function Scanner:isRunning() return self.run ~= nil end
function Scanner:wantsLines() return self.capture:wantsLines() end
function Scanner:feed(line) return self.capture:feed(line) end

function Scanner:event(kind, text)
  if self.onEvent then pcall(self.onEvent, kind, text) end
end

-- Only the read-only forms eqcheck needs leave this module.
function M.isEqRead(cmd)
  if not sender.isAllowed(cmd) then return false end
  return cmd == "wearable" or string.find(cmd, "^compare ") ~= nil
    or string.find(cmd, "^invdetails ") ~= nil
end

function Scanner:sendSafe(cmd)
  if not M.isEqRead(cmd) then
    self.refused[#self.refused + 1] = cmd
    self:event("refused", tostring(cmd))
    return false
  end
  if self.send(cmd) == false then return false end
  self:event("sent", cmd)
  return true
end

function Scanner:startTimer(seconds, fn)
  local entry = { live = true }
  entry.handle = self.timer(seconds, function()
    if not entry.live then return end
    entry.live = false
    self.timers[entry] = nil
    fn()
  end)
  if entry.live then self.timers[entry] = true end
  return entry
end

function Scanner:cancelTimer(entry)
  if not entry or not entry.live then return end
  entry.live = false
  self.timers[entry] = nil
  if self.cancelTimerFn and entry.handle ~= nil then pcall(self.cancelTimerFn, entry.handle) end
end

function Scanner:cancelAllTimers()
  local list = {}
  for entry in pairs(self.timers) do list[#list + 1] = entry end
  for _, entry in ipairs(list) do self:cancelTimer(entry) end
end

-- Send `cmd` once the minimum delay has passed, and collect a `kind` block.
-- cb(captureResult) runs once, unless the job is stopped first.
function Scanner:request(run, kind, cmd, cb)
  local cfg = self.config
  local timeout = tonumber(cfg.timeout) or 5
  local function go()
    if self.run ~= run then return end
    local timeoutEntry
    local id, err = self.capture:expect(kind, {
      timeout = timeout,
      onDone = function(result)
        self:cancelTimer(timeoutEntry)
        if self.run ~= run then return end
        cb(result)
      end,
    })
    if not id then
      cb({ kind = kind, status = "error", error = err })
      return
    end
    self.lastSend = self.clock()
    if run.result.sent then run.result.sent[#run.result.sent + 1] = cmd end
    if not self:sendSafe(cmd) then
      self.capture:cancel()
      return
    end
    -- With a synchronous transport the block may already be complete.
    if self.capture.req and self.capture.req.id == id then
      timeoutEntry = self:startTimer(timeout, function() self.capture:timeout(id) end)
    end
  end
  local wait = 0
  if self.lastSend then wait = self.lastSend + (tonumber(cfg.sendDelay) or 0) - self.clock() end
  if wait > 0 then self:startTimer(wait, go) else go() end
end

-- Jobs: one at a time. eqcheck deep (aard.eq_deep) runs as a job too.
function Scanner:startJob(result, onDone)
  if self.run then return nil, "a scan is already running" end
  if self.capture:isPending() then return nil, "another capture is pending" end
  local run = { result = result, onDone = onDone }
  self.run = run
  return run
end

function Scanner:finishJob(run, status)
  if self.run ~= run then return false end
  self.run = nil
  self:cancelAllTimers()
  run.result.status = status
  if run.onDone then run.onDone(run.result) end
  return true
end

-- Start a sweep. Returns true, or false and a reason when a job runs.
function Scanner:sweep(opts, onDone)
  opts = opts or {}
  local result = { compares = {}, errors = {}, slots = {}, fromCache = {}, sent = {} }
  local run, why = self:startJob(result, onDone)
  if not run then return false, why end
  local cachedFn = opts.cached or function() return nil end

  local function stepCompare(i)
    local slot = result.slots[i]
    if not slot then return self:finishJob(run, "ok") end
    local hit = cachedFn(slot)
    if hit then
      result.compares[slot] = hit
      result.fromCache[slot] = true
      return stepCompare(i + 1)
    end
    local cmd = sender.compareCommand(slot)
    if not cmd then
      result.compares[slot] = { status = "error", candidates = {} }
      result.errors[#result.errors + 1] = "compare " .. tostring(slot) .. ": bad slot name"
      return stepCompare(i + 1)
    end
    self:request(run, "compare", cmd, function(r)
      if r.status == "ok" then
        result.compares[slot] = r.parsed
      else
        result.compares[slot] = { status = r.status, candidates = {} }
        result.errors[#result.errors + 1] = "compare " .. slot .. ": " .. r.status
      end
      stepCompare(i + 1)
    end)
  end

  local function withWearable(w)
    result.wearable = w
    local ok, slots = pcall(opts.slotsFor or function() return {} end, w)
    result.slots = ok and slots or {}
    stepCompare(1)
  end

  if opts.wearable then
    result.wearableCached = true
    withWearable(opts.wearable)
  else
    self:request(run, "wearable", "wearable", function(r)
      if r.status ~= "ok" then
        result.errors[#result.errors + 1] = "wearable: " .. r.status
        return self:finishJob(run, "failed")
      end
      if #r.parsed.order == 0 then
        result.errors[#result.errors + 1] = "wearable: no slots parsed"
        return self:finishJob(run, "failed")
      end
      withWearable(r.parsed)
    end)
  end
  return true
end

-- Abort the running job. onDone gets the partial result with status
-- "stopped". Returns true if a job was running.
function Scanner:stop()
  local run = self.run
  if not run then return false end
  self.run = nil
  self:cancelAllTimers()
  self.capture:cancel()
  run.result.status = "stopped"
  if run.onDone then run.onDone(run.result) end
  return true
end

function Scanner:shutdown()
  self:stop()
  self:cancelAllTimers()
end

return M
