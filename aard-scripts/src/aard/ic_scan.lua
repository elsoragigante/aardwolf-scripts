-- aard.ic_scan (ported from aard-invclean 0.5.0, invclean.scan): the deep
-- scan, `invdetails <id>` one item at a time. Lua 5.1, no Mudlet APIs: the
-- transport is injected.
--
-- Session C: invclean's inventory scan (invdata, keyring data, invdata
-- <bag>) is gone: carried items, keys and bag contents come from aard's
-- inventory model (aard.ic builds the old scan result from it). What is
-- left is the deep scan, unchanged.
--
-- READ-ONLY. Every command goes through Scanner:sendSafe, which refuses
-- anything but M.ALLOWED (invclean's four read forms; this module only ever
-- builds `invdetails <id>`, through aard.sender).
--
--   local scanner = scan.new{ send, timer, cancelTimer, clock, config, onEvent }
--   scanner:feed(line)          -- every incoming line; returns consumed, hide
--   scanner:deep(items, { onItem = function(item, details) end }, function(result) end)
--   scanner:stop()
--
-- Deep scan: `invdetails <id>` for each item given, one at a time, at least
-- config.deepDelayMs apart. Each reply's header id must match the item; a
-- timeout or a mismatch ends the deep scan (status "timeout" / "failed") so
-- replies can never be attributed to the wrong item.
--   result = { status = "ok"|"timeout"|"failed"|"stopped", total, fetched,
--              errors = { ... }, sent = { ... } }
local capture = require("aard.ic_capture")
local invdetails = require("aard.ic_invdetails")
local util = require("aard.ic_util")
local itemdata = require("aard.itemdata")
local defaults = require("aard.ic_config")
local sender = require("aard.sender")

local M = {}

-- The only commands this package may send (all read-only).
M.ALLOWED = { "^invdata$", "^invdata %d+$", "^keyring data$", "^invdetails %d+$" }

function M.isAllowed(cmd)
  if type(cmd) ~= "string" then return false end
  for _, p in ipairs(M.ALLOWED) do
    if string.find(cmd, p) then return true end
  end
  return false
end

local Scanner = {}
Scanner.__index = Scanner

function M.new(opts)
  local s = setmetatable({}, Scanner)
  s.send = assert(opts.send, "scan.new: send is required")
  s.timer = assert(opts.timer, "scan.new: timer is required")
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

function Scanner:event(kind, text)
  if self.onEvent then pcall(self.onEvent, kind, text) end
end

-- The one place a command leaves this module. Refuses anything not allowed.
function Scanner:sendSafe(cmd)
  if not M.isAllowed(cmd) then
    self.refused[#self.refused + 1] = cmd
    self:event("refused", cmd)
    return false
  end
  self.send(cmd)
  self:event("sent", cmd)
  return true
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
function Scanner:request(run, kind, cmd, meta, cb)
  local cfg = self.config
  local function go()
    if self.run ~= run then return end
    local timeoutEntry
    local id, err = self.capture:expect(kind, {
      timeout = cfg.timeout,
      containerId = meta and meta.containerId,
      onDone = function(result)
        self:cancelTimer(timeoutEntry)
        if self.run ~= run then return end
        self:event("captured", string.format("%s: %s, %d row%s", cmd, result.status,
          #(result.items or {}), #(result.items or {}) == 1 and "" or "s"))
        cb(result)
      end,
    })
    if not id then
      cb({ kind = kind, status = "error", error = err })
      return
    end
    self.lastSend = self.clock()
    run.result.sent[#run.result.sent + 1] = cmd
    if not self:sendSafe(cmd) then
      self.capture:cancel()
      return
    end
    -- With a synchronous transport the block may already be complete.
    if self.capture.req and self.capture.req.id == id then
      timeoutEntry = self:startTimer(cfg.timeout, function()
        self.capture:timeout(id)
      end)
    end
  end
  local wait = 0
  local delay = (meta and meta.delay) or cfg.sendDelay
  if self.lastSend then
    wait = self.lastSend + delay - self.clock()
  end
  if wait > 0 then
    self:startTimer(wait, go)
  else
    go()
  end
end

function Scanner:finishJob(run, status)
  if self.run ~= run then return false end
  self.run = nil
  self:cancelAllTimers()
  run.result.status = status
  if run.onDone then run.onDone(run.result) end
  return true
end

-- Start a deep scan of `items` (invdata rows). opts.onItem(item, details)
-- runs for each item read, so a stopped scan keeps what it got.
function Scanner:deep(items, opts, onDone)
  if self.run then return false, "a scan is already running" end
  if self.capture:isPending() then return false, "another capture is pending" end
  opts = opts or {}
  local delay = (tonumber(self.config.deepDelayMs) or 150) / 1000
  local result = { total = #items, fetched = 0, errors = {}, sent = {} }
  local run = { result = result, onDone = onDone }
  self.run = run

  local function step(i)
    local item = items[i]
    if not item then return self:finishJob(run, "ok") end
    local cmd = sender.invdetailsCommand(item.id)
    self:request(run, "invdetails", cmd, { delay = delay }, function(r)
      if r.status ~= "ok" then
        result.errors[#result.errors + 1] = cmd .. ": " .. r.status
        return self:finishJob(run, r.status == "timeout" and "timeout" or "failed")
      end
      local body = {}
      for _, l in ipairs(r.lines or {}) do
        local t = util.trim(l)
        if t ~= "{invdetails}" and t ~= "{/invdetails}" then body[#body + 1] = t end
      end
      local details = invdetails.parseBlock(body)
      if details.id ~= item.id then
        result.errors[#result.errors + 1] = cmd .. ": reply was for "
          .. (details.id and string.format("%.0f", details.id) or "no header")
        return self:finishJob(run, "failed")
      end
      result.fetched = result.fetched + 1
      if opts.onItem then opts.onItem(item, details) end
      step(i + 1)
    end)
  end
  step(1)
  return true
end

-- Abort a running scan. onDone gets the partial result with status "stopped".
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
