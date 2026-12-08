-- inveq.scan: send the scan commands one at a time and collect the parsed
-- blocks. Lua 5.1, no Mudlet APIs: the transport is injected.
--
--   local scanner = scan.new{
--     send        = function(cmd) end,                 -- send one game command
--     timer       = function(seconds, fn) return h end, -- one-shot timer
--     cancelTimer = function(h) end,                   -- optional
--     clock       = function() return seconds end,
--     config      = require("inveq.config"),           -- timeout, sendDelay, ignore, promptPattern
--   }
--   scanner:feed(line)            -- every incoming line; returns consumed, hide
--   scanner:scan({ refresh = false, ignore = {...} }, function(result) end)
--   scanner:stop()
--
-- Steps:
--   1. wearable (cached after the first success; opts.refresh clears it)
--   2. eqdata: the occupied slots, minus the ignore list
--   3. `compare <slot> wearable` for each occupied slot, in wearable order
--   4. invdata
-- Only one command is in flight at a time; commands are at least
-- config.sendDelay seconds apart.
--
-- result = {
--   status   = "ok" | "failed" | "stopped",
--   wearable, eqdata, invdata,          -- parsed tables (nil if that step failed)
--   slots    = { "head", "torso", ... }, -- the occupied slots compared, in order
--   compares = { slot -> compare.parse result, or { status = "timeout", candidates = {} } },
--   errors   = { "compare head: timeout", ... },
--   wearableCached = true when step 1 used the cache,
-- }
local capture = require("inveq.capture")
local defaults = require("inveq.config")

local M = {}

local Scanner = {}
Scanner.__index = Scanner

function M.new(opts)
  local s = setmetatable({}, Scanner)
  s.send = assert(opts.send, "scan.new: send is required")
  s.timer = assert(opts.timer, "scan.new: timer is required")
  s.cancelTimerFn = opts.cancelTimer
  s.clock = opts.clock or os.time
  s.config = opts.config or defaults
  s.capture = opts.capture or capture.new{
    clock = s.clock,
    promptPattern = s.config.promptPattern,
    timeout = s.config.timeout,
  }
  s.timers = {}
  s.run = nil
  s.wearable = nil
  s.lastSend = nil
  return s
end

function Scanner:isRunning()
  return self.run ~= nil
end

function Scanner:wantsLines()
  return self.capture:wantsLines()
end

function Scanner:feed(line)
  return self.capture:feed(line)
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
  if self.cancelTimerFn and entry.handle ~= nil then
    pcall(self.cancelTimerFn, entry.handle)
  end
end

function Scanner:cancelAllTimers()
  local list = {}
  for entry in pairs(self.timers) do list[#list + 1] = entry end
  for _, entry in ipairs(list) do self:cancelTimer(entry) end
end

-- Send `cmd` once the minimum delay has passed, and collect a `kind` block.
-- cb(captureResult) runs once, unless the scan is stopped first.
function Scanner:request(run, kind, cmd, cb)
  local cfg = self.config
  local function go()
    if self.run ~= run then return end
    local timeoutEntry
    local id, err = self.capture:expect(kind, {
      timeout = cfg.timeout,
      wearable = self.wearable,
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
    self.send(cmd)
    -- With a synchronous transport the block may already be complete.
    if self.capture.req and self.capture.req.id == id then
      timeoutEntry = self:startTimer(cfg.timeout, function()
        self.capture:timeout(id)
      end)
    end
  end
  local wait = 0
  if self.lastSend then
    wait = self.lastSend + cfg.sendDelay - self.clock()
  end
  if wait > 0 then
    self:startTimer(wait, go)
  else
    go()
  end
end

local function toSet(list)
  local set = {}
  for _, v in ipairs(list or {}) do set[v] = true end
  return set
end

-- Jobs. A scan is one job; inveq.deep runs its invdetails lookups as another
-- job on the same scanner, so both share the capture machine, the pacing
-- (sendDelay) and stop(). Only one job runs at a time.
--   local run = scanner:startJob(result, onDone)   -- nil, reason when busy
--   scanner:request(run, kind, cmd, cb)
--   scanner:finishJob(run, status)                 -- sets result.status, calls onDone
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

-- Start a scan. Returns true, or false and a reason when one is running.
function Scanner:scan(opts, onDone)
  local result = { compares = {}, errors = {}, slots = {} }
  local run, why = self:startJob(result, onDone)
  if not run then return false, why end
  opts = opts or {}
  if opts.refresh then self.wearable = nil end
  local ignore = toSet(opts.ignore or self.config.ignore)

  local function finish(status)
    self:finishJob(run, status)
  end

  local function fail(msg)
    result.errors[#result.errors + 1] = msg
    finish("failed")
  end

  local function stepInvdata()
    self:request(run, "invdata", "invdata", function(r)
      if r.status == "ok" then
        result.invdata = r.parsed
      else
        result.errors[#result.errors + 1] = "invdata: " .. r.status
      end
      finish("ok")
    end)
  end

  local function stepCompare(i)
    local slot = result.slots[i]
    if not slot then return stepInvdata() end
    self:request(run, "compare", "compare " .. slot .. " wearable", function(r)
      if r.status == "ok" then
        result.compares[slot] = r.parsed
      else
        result.compares[slot] = { status = r.status, candidates = {} }
        result.errors[#result.errors + 1] = "compare " .. slot .. ": " .. r.status
      end
      stepCompare(i + 1)
    end)
  end

  local function stepEqdata()
    self:request(run, "eqdata", "eqdata", function(r)
      if r.status ~= "ok" then return fail("eqdata: " .. r.status) end
      result.eqdata = r.parsed
      for _, keyword in ipairs(self.wearable.order) do
        if r.parsed.bySlot[keyword] and not ignore[keyword] then
          result.slots[#result.slots + 1] = keyword
        end
      end
      stepCompare(1)
    end)
  end

  if self.wearable then
    result.wearable = self.wearable
    result.wearableCached = true
    stepEqdata()
  else
    self:request(run, "wearable", "wearable", function(r)
      if r.status ~= "ok" then return fail("wearable: " .. r.status) end
      if #r.parsed.order == 0 then return fail("wearable: no slots parsed") end
      self.wearable = r.parsed
      result.wearable = r.parsed
      stepEqdata()
    end)
  end
  return true
end

-- Abort a running scan. onDone gets the partial result with status "stopped".
-- Returns true if a scan was running.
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

-- Stop everything and drop timers (used on uninstall).
function Scanner:shutdown()
  self:stop()
  self:cancelAllTimers()
end

return M
