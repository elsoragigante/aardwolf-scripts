-- invclean.scan: send the read-only scan commands one at a time and collect
-- the parsed blocks. Lua 5.1, no Mudlet APIs: the transport is injected.
-- Adapted from aard-inveq (inveq.scan).
--
-- READ-ONLY (Sessions 1 and 2). Every command goes through Scanner:sendSafe,
-- which refuses anything but the commands in M.ALLOWED (invdata,
-- invdata <id>, keyring data, invdetails <id>). tests/test_safety.lua fails
-- if any other command is sent.
--
--   local scanner = scan.new{
--     send        = function(cmd) end,                  -- send one game command
--     timer       = function(seconds, fn) return h end, -- one-shot timer
--     cancelTimer = function(h) end,                    -- optional
--     clock       = function() return seconds end,
--     config      = require("invclean.config"),         -- timeout, sendDelay, promptPattern
--     onEvent     = function(kind, text) end,           -- optional: "sent", "captured" (debug)
--   }
--   scanner:feed(line)          -- every incoming line; returns consumed, hide
--   scanner:scan(function(result) end)
--   scanner:deep(items, { onItem = function(item, details) end }, function(result) end)
--   scanner:stop()
--
-- Steps, each waiting for the previous block to finish:
--   1. invdata                 (top-level inventory)
--   2. keyring data            (keys)
--   3. invdata <id>            for every type-11 (container) item from step 1
--
-- result = {
--   status     = "ok" | "failed" | "stopped",
--   inventory  = { item, ... } or nil (step 1 failed),
--   keys       = { item, ... } or nil (step 2 failed),
--   containers = { { item = <container item>, status = "ok"|"timeout"|...,
--                    items = { item, ... } }, ... }   in inventory order
--   errors     = { "keyring data: timeout", ... },
--   sent       = { "invdata", "keyring data", ... },
-- }
-- Deep scan (scanner:deep): `invdetails <id>` for each item given, one at a
-- time, at least config.deepDelayMs apart. Each reply's header id must match
-- the item; a timeout or a mismatch ends the deep scan (status "timeout" /
-- "failed") so replies can never be attributed to the wrong item.
--   result = { status = "ok"|"timeout"|"failed"|"stopped", total, fetched,
--              errors = { ... }, sent = { ... } }
local capture = require("invclean.capture")
local invdetails = require("invclean.invdetails")
local util = require("invclean.util")
local itemdata = require("invclean.itemdata")
local defaults = require("invclean.config")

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

-- Start a scan. Returns true, or false and a reason when one is running.
function Scanner:scan(onDone)
  if self.run then return false, "a scan is already running" end
  if self.capture:isPending() then return false, "another capture is pending" end
  local result = { containers = {}, errors = {}, sent = {} }
  local run = { result = result, onDone = onDone }
  self.run = run

  local function finish(status) self:finishJob(run, status) end

  local function stepContainer(i)
    local entry = result.containers[i]
    if not entry then return finish("ok") end
    local cmd = "invdata " .. string.format("%.0f", entry.item.id)
    self:request(run, "invdata", cmd, { containerId = entry.item.id }, function(r)
      entry.status = r.status
      if r.status == "ok" then
        entry.items = r.items
      else
        entry.items = {}
        result.errors[#result.errors + 1] = cmd .. ": " .. r.status
      end
      stepContainer(i + 1)
    end)
  end

  local function stepKeyring()
    self:request(run, "keyring", "keyring data", nil, function(r)
      if r.status == "ok" then
        result.keys = r.items
      else
        result.errors[#result.errors + 1] = "keyring data: " .. r.status
      end
      stepContainer(1)
    end)
  end

  self:request(run, "invdata", "invdata", nil, function(r)
    if r.status ~= "ok" then
      result.errors[#result.errors + 1] = "invdata: " .. r.status
      return finish("failed")
    end
    result.inventory = r.items
    for _, item in ipairs(r.items) do
      if item.type == itemdata.CONTAINER then
        result.containers[#result.containers + 1] = { item = item, status = "pending", items = {} }
      end
    end
    stepKeyring()
  end)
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
    local cmd = "invdetails " .. string.format("%.0f", item.id)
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
