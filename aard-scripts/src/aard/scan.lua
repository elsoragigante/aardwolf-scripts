-- aard.scan: read jobs. Send read-only commands one at a time, each waiting
-- for its closing tag, and collect the parsed rows. Lua 5.1, no Mudlet APIs:
-- the transport is injected. Adapted from aard-invclean (invclean.scan).
--
-- Every command goes through Scanner:sendSafe, which refuses anything
-- aard.sender.isAllowed rejects, and then through the glue's gate.
--
--   local s = scan.new{ send, timer, cancelTimer, clock, config, onEvent }
--   s:feed(line) -> consumed, hide          (every incoming line)
--   s:seed(function(result) end)            full scan
--   s:read(steps, function(result) end)     steps = { { scope = "carried" }, { scope = { bag = id } }, ... }
--   s:stop()
--
-- seed: invdata, eqdata, keyring data, then invdata <id> for every top-level
-- container (type 11) found by invdata. Any step that does not finish
-- (timeout, stop) fails the whole job.
--   result = { status = "ok"|"failed"|"stopped", inventory, worn, keys,
--              containers = { [bagId] = rows }, bagOrder = { ids }, errors, sent }
-- read:
--   result = { status, reads = { { scope, rows }, ... }, errors, sent }
local capture = require("aard.capture")
local itemdata = require("aard.itemdata")
local sender = require("aard.sender")

local M = {}

-- The command and block kind for a scope.
function M.stepFor(scope)
  if scope == "carried" then return "invdata", "invdata", nil end
  if scope == "worn" then return "eqdata", "eqdata", nil end
  if scope == "keyring" then return "keyring", "keyring data", nil end
  if type(scope) == "table" and scope.bag then
    return "invdata", sender.containerCommand(scope.bag), scope.bag
  end
  return nil
end

local Scanner = {}
Scanner.__index = Scanner

function M.new(opts)
  local s = setmetatable({}, Scanner)
  s.send = assert(opts.send, "scan.new: send is required")
  s.timer = assert(opts.timer, "scan.new: timer is required")
  s.cancelTimerFn = opts.cancelTimer
  s.clock = opts.clock or os.time
  s.config = opts.config or {}
  s.onEvent = opts.onEvent
  s.capture = capture.new{ clock = s.clock, promptPattern = s.config.promptPattern,
    timeout = s.config.timeout }
  s.timers = {}
  s.run = nil
  s.lastSend = nil
  s.refused = {}
  return s
end

function Scanner:event(kind, text)
  if self.onEvent then pcall(self.onEvent, kind, text) end
end

-- The one place a command leaves this module.
function Scanner:sendSafe(cmd)
  if not sender.isAllowed(cmd) or cmd == "invmon" then
    self.refused[#self.refused + 1] = cmd
    self:event("refused", cmd)
    return false
  end
  if self.send(cmd) == false then return false end
  self:event("sent", cmd)
  return true
end

function Scanner:isRunning() return self.run ~= nil end
function Scanner:wantsLines() return self.capture:wantsLines() end
function Scanner:feed(line) return self.capture:feed(line) end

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

-- Send `cmd` after the minimum delay and collect a `kind` block.
function Scanner:request(run, kind, cmd, containerId, cb)
  local cfg = self.config
  local timeout = tonumber(cfg.timeout) or 5
  local function go()
    if self.run ~= run then return end
    local timeoutEntry
    local id, err = self.capture:expect(kind, {
      timeout = timeout,
      containerId = containerId,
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
    if self.capture.req and self.capture.req.id == id then
      timeoutEntry = self:startTimer(timeout, function() self.capture:timeout(id) end)
    end
  end
  local wait = 0
  if self.lastSend then wait = self.lastSend + (tonumber(cfg.sendDelay) or 0) - self.clock() end
  if wait > 0 then self:startTimer(wait, go) else go() end
end

function Scanner:finishJob(run, status)
  if self.run ~= run then return false end
  self.run = nil
  self:cancelAllTimers()
  run.result.status = status
  if run.onDone then pcall(run.onDone, run.result) end
  return true
end

local function stepRunner(self, run, steps, onStep)
  local function nextStep(i)
    local st = steps[i]
    if not st then return self:finishJob(run, "ok") end
    local kind, cmd, containerId = M.stepFor(st.scope)
    if not cmd then
      run.result.errors[#run.result.errors + 1] = "bad step " .. tostring(st.scope)
      return self:finishJob(run, "failed")
    end
    self:request(run, kind, cmd, containerId, function(r)
      if r.status ~= "ok" then
        run.result.errors[#run.result.errors + 1] = cmd .. ": " .. tostring(r.status)
        return self:finishJob(run, "failed")
      end
      onStep(st, r.items, steps)
      nextStep(i + 1)
    end)
  end
  nextStep(1)
end

function Scanner:seed(onDone)
  if self.run then return false, "a read is already running" end
  if self.capture:isPending() then return false, "another capture is pending" end
  local result = { containers = {}, bagOrder = {}, errors = {}, sent = {} }
  local run = { result = result, onDone = onDone }
  self.run = run
  local steps = { { scope = "carried" }, { scope = "worn" }, { scope = "keyring" } }
  stepRunner(self, run, steps, function(st, rows, list)
    if st.scope == "carried" then
      result.inventory = rows
      for _, row in ipairs(rows) do
        if row.type == itemdata.CONTAINER then
          list[#list + 1] = { scope = { bag = row.id } }
          result.bagOrder[#result.bagOrder + 1] = row.id
        end
      end
    elseif st.scope == "worn" then
      result.worn = rows
    elseif st.scope == "keyring" then
      result.keys = rows
    else
      result.containers[st.scope.bag] = rows
    end
  end)
  return true
end

function Scanner:read(steps, onDone)
  if self.run then return false, "a read is already running" end
  if self.capture:isPending() then return false, "another capture is pending" end
  local result = { reads = {}, errors = {}, sent = {} }
  local run = { result = result, onDone = onDone }
  self.run = run
  stepRunner(self, run, steps, function(st, rows)
    result.reads[#result.reads + 1] = { scope = st.scope, rows = rows }
  end)
  return true
end

-- Abort: onDone gets the partial result with status "stopped".
function Scanner:stop()
  local run = self.run
  if not run then return false end
  self.run = nil
  self:cancelAllTimers()
  self.capture:cancel()
  run.result.status = "stopped"
  if run.onDone then pcall(run.onDone, run.result) end
  return true
end

return M
