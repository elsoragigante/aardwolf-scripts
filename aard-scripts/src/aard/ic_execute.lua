-- aard.ic_execute (ported from aard-invclean 0.5.0, invclean.execute): runs a queue of actions (keep / sell / dispose), one
-- command at a time, and stops on anything unexpected. Lua 5.1, no Mudlet
-- APIs: the transport, timers and clock are injected.
--
--   local ex = execute.new{
--     send = function(cmd) end,           -- the glue's gate (allowlist again)
--     timer = function(seconds, fn) return h end, cancelTimer = function(h) end,
--     config = require("aard.ic_config"),  -- actionDelayMs, actionTimeout, promptPattern
--     onLog = function(kind, text) end,      -- "SEND", "RECV", "SKIP", "STOP", ...
--     onUnknown = function(cmd, lines, why) end,
--   }
--   ex:run(steps, check, onDone)
--     steps : { { kind = "keep"|"sell"|"dispose", target = snapshot }, ... }
--     check : function(kind, target) -> { item, details, verdict } | nil, why
--             called right before each step is sent (revalidation)
--   ex:feed(line)   every incoming line (never consumes or hides anything)
--   ex:stop()       abort: nothing more is sent
--
-- Per command: the command is made ONLY by actions.build(kind, id) and sent
-- through Executor:sendAction, the one send in this module. The reply is the
-- lines after it up to the next prompt (a reply may start on the prompt's
-- own line; a bare prompt before any reply line is ignored). actions.judge()
-- accepts only the expected lines. Anything else, or no prompt within
-- config.actionTimeout seconds, stops the queue.
-- Dispose = `drop <id>`, then `sacrifice <id>` the moment "You drop <name>."
-- is seen (no delay, no waiting for the prompt). Other steps are
-- config.actionDelayMs apart.
--
--
-- Session C (aard-scripts) additions:
--   * {invmon} / {invitem} tags are cut out of every line before it is
--     judged (the model consumes them; they are never reply text), and the
--     lines of ic_messages.unrelated (a kill, experience, loot, an
--     autosacrifice that names something else) are skipped: logged IGNORED,
--     never an anomaly, never the reply.
--   * ex:run(steps, check, onDone, opts): opts.before(step, done) runs
--     before each step's check (aard.ic's verify read); done(nil) goes on,
--     done({ skip = why }) skips the step (nothing sent), done({ stop = why,
--     lines }) stops the run as an anomaly. opts.afterStep(record) runs
--     when a step has its outcome (invmon confirmations).
--   * the prompt is recognized through aard.prompt (bonus indicators).
--
-- result = { status = "ok"|"stopped"|"anomaly"|"timeout",
--            records = { record, ... },  notSent = { target, ... },
--            anomaly = { cmd, lines, reason } or nil }
-- record = { kind, target, item, status, gold, keeper, reason, floor, replies }
--   status: "sold" | "refused" | "kept" | "disposed" | "skipped" | "unconfirmed"
--   floor : true when the item may be lying on the floor (dropped, sacrifice
--           not confirmed)
local actions = require("aard.ic_actions")
local messages = require("aard.ic_messages")
local util = require("aard.ic_util")
local defaults = require("aard.ic_config")

local M = {}

local Ex = {}
Ex.__index = Ex

function M.new(opts)
  local ex = setmetatable({}, Ex)
  ex.send = assert(opts.send, "execute.new: send is required")
  ex.timer = assert(opts.timer, "execute.new: timer is required")
  ex.cancelTimerFn = opts.cancelTimer
  ex.config = opts.config or defaults
  ex.onLog = opts.onLog
  ex.onUnknown = opts.onUnknown
  ex.job = nil
  ex.wait = nil
  ex.timers = {}
  ex.refusedCmds = {}
  return ex
end

function Ex:log(kind, text)
  if self.onLog then pcall(self.onLog, kind, text) end
end

function Ex:isRunning() return self.job ~= nil end

-- The line without {invmon}/{invitem} tags (Session C): the model consumes
-- them; an {invitem} row runs to the end of the line.
function M.stripTags(s)
  s = string.gsub(tostring(s or ""), "{invmon}%-?%d+,%d+,%-?%d+,%-?%d+", "")
  s = string.gsub(s, "{invitem}.*$", "")
  return s
end
function Ex:wantsLines() return self.wait ~= nil end

function Ex:startTimer(seconds, fn)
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

function Ex:cancelTimer(entry)
  if not entry or not entry.live then return end
  entry.live = false
  self.timers[entry] = nil
  if self.cancelTimerFn and entry.handle ~= nil then pcall(self.cancelTimerFn, entry.handle) end
end

function Ex:cancelAllTimers()
  local list = {}
  for e in pairs(self.timers) do list[#list + 1] = e end
  for _, e in ipairs(list) do self:cancelTimer(e) end
end

-- The one place a mutating command leaves this module.
function Ex:sendAction(kind, id)
  local cmd, why = actions.build(kind, id)
  if not cmd or not actions.isMutating(cmd) then
    self.refusedCmds[#self.refusedCmds + 1] = tostring(kind) .. " " .. tostring(id)
    self:log("REFUSED", tostring(why))
    return nil
  end
  self.send(cmd)
  self:log("SEND", cmd)
  return cmd
end

function Ex:run(steps, check, onDone, opts)
  if self.job then return false, "actions are already running" end
  opts = opts or {}
  local job = { steps = steps or {}, check = check, onDone = onDone, i = 0,
    before = opts.before, afterStep = opts.afterStep,
    result = { status = "running", records = {}, notSent = {} } }
  self.job = job
  self:log("BEGIN", #job.steps .. " step" .. (#job.steps == 1 and "" or "s"))
  self:nextStep(job)
  return true
end

function Ex:finish(job, status)
  if self.job ~= job then return end
  self.job = nil
  self.wait = nil
  self:cancelAllTimers()
  local r = job.result
  r.status = status
  for k = job.i + 1, #job.steps do r.notSent[#r.notSent + 1] = job.steps[k].target end
  self:log("END", status)
  if job.onDone then job.onDone(r) end
end

function Ex:nextStep(job)
  if self.job ~= job then return end
  job.i = job.i + 1
  local step = job.steps[job.i]
  if not step then return self:finish(job, "ok") end
  local record = { kind = step.kind, target = step.target, replies = {} }
  job.result.records[#job.result.records + 1] = record
  if job.before and actions.SENDS[step.kind] and job.check then
    job.verifying = true
    local called = false
    job.before(step, function(res)
      if called or self.job ~= job then return end
      called = true
      job.verifying = false
      if res and res.stop then
        record.status, record.reason = "skipped", res.stop
        return self:stopAnomaly(job, record, nil, res.lines or {}, res.stop, "anomaly")
      end
      if res and res.skip then
        record.status, record.reason = "skipped", res.skip
        self:log("SKIP", string.format("%s %s (%s): %s", step.kind,
          tostring(actions.idString(step.target and step.target.id)),
          tostring(step.target and step.target.name), tostring(res.skip)))
        return self:nextStep(job)
      end
      self:checkAndIssue(job, step, record)
    end)
    return
  end
  self:checkAndIssue(job, step, record)
end

function Ex:checkAndIssue(job, step, record)
  local ok, why
  if not actions.SENDS[step.kind] then
    ok, why = nil, "unknown action"
  elseif not job.check then
    ok, why = nil, "no revalidation"
  else
    ok, why = job.check(step.kind, step.target)
  end
  if not ok then
    record.status, record.reason = "skipped", why
    self:log("SKIP", string.format("%s %s (%s): %s", step.kind,
      tostring(actions.idString(step.target and step.target.id)),
      tostring(step.target and step.target.name), tostring(why)))
    return self:nextStep(job)
  end
  record.item = ok.item
  local first = step.kind == "dispose" and "drop" or step.kind
  self:issue(job, first, record)
end

function Ex:issue(job, cmdKind, record)
  local cmd = self:sendAction(cmdKind, record.item.id)
  if not cmd then
    record.status, record.reason = "skipped", "command refused by the builder"
    return self:stopAnomaly(job, record, nil, {}, "command refused")
  end
  local w = { job = job, cmd = cmd, cmdKind = cmdKind, record = record, lines = {} }
  self.wait = w
  w.timer = self:startTimer(tonumber(self.config.actionTimeout) or 3, function()
    if self.wait ~= w then return end
    self.wait = nil
    self:log("TIMEOUT", cmd)
    self:outcome(w, { outcome = "unknown", lines = w.lines }, "no reply within "
      .. (tonumber(self.config.actionTimeout) or 3) .. " s", "timeout")
  end)
end

function Ex:feed(line)
  local w = self.wait
  if not w then return end
  line = string.gsub(tostring(line or ""), "\r$", "")
  self:log("RECV", line)
  local body, hasPrompt = util.stripPrompt(line, self.config.promptPattern)
  body = util.trim(M.stripTags(body))
  if hasPrompt then
    if #w.lines > 0 then return self:complete(w) end   -- text after it is not ours
    if body == "" then return end                       -- the prompt before the reply
  end
  if body == "" then return end
  local unrelated = messages.unrelated(body, w.record.item)
  if unrelated then
    self:log("IGNORED", unrelated .. ": " .. body)
    w.ignored = (w.ignored or 0) + 1
    return
  end
  w.lines[#w.lines + 1] = body
  if w.cmdKind == "drop" and actions.judge("drop", w.record.item, w.lines).outcome == "ok" then
    return self:complete(w)   -- sacrifice at once: the shortest drop-to-sacrifice gap
  end
end

function Ex:complete(w)
  if self.wait ~= w then return end
  self.wait = nil
  self:cancelTimer(w.timer)
  local j = actions.judge(w.cmdKind, w.record.item, w.lines)
  self:outcome(w, j, "unrecognized reply", "anomaly")
end

function Ex:outcome(w, j, why, stopStatus)
  local job, record = w.job, w.record
  record.replies[#record.replies + 1] = { cmd = w.cmd, lines = w.lines }
  if job.afterStep and (j.outcome ~= "unknown") and w.cmdKind ~= "drop" then
    -- the step has its outcome (a drop goes on to its sacrifice first)
    local r = record
    local fn = job.afterStep
    local status = (w.cmdKind == "sell" and (j.outcome == "refused" and "refused" or "sold"))
      or (w.cmdKind == "keep" and "kept") or "disposed"
    pcall(fn, r, status)
  end
  if j.outcome == "unknown" then
    if self.onUnknown then pcall(self.onUnknown, w.cmd, w.lines, why) end
    record.status, record.reason = "unconfirmed", why .. " after '" .. w.cmd .. "'"
    if w.cmdKind == "sacrifice" or w.cmdKind == "drop" then record.floor = true end
    return self:stopAnomaly(job, record, w.cmd, w.lines, why, stopStatus)
  end
  local k = w.cmdKind
  if k == "drop" then
    record.dropped = true
    return self:issue(job, "sacrifice", record)
  end
  if k == "sacrifice" then
    record.status, record.gold, record.crumbled = "disposed", j.gold, j.crumbled
  elseif k == "keep" then
    record.status = "kept"
  elseif k == "sell" then
    if j.outcome == "refused" then
      record.status, record.keeper = "refused", j.keeper
    else
      record.status, record.gold, record.keeper = "sold", j.gold, j.keeper
    end
  end
  local delay = (tonumber(self.config.actionDelayMs) or 300) / 1000
  self:startTimer(delay, function() self:nextStep(job) end)
end

function Ex:stopAnomaly(job, record, cmd, lines, why, status)
  job.result.anomaly = { cmd = cmd, lines = lines, reason = why }
  self:log("STOP", tostring(why) .. (cmd and (" after " .. cmd) or ""))
  self:finish(job, status or "anomaly")
end

-- Abort: nothing more is sent. A command already sent is "unconfirmed".
function Ex:stop()
  local job = self.job
  if not job then return false end
  local w = self.wait
  if w then
    w.record.status, w.record.reason = "unconfirmed", "stopped before the reply to '" .. w.cmd .. "'"
    if w.cmdKind == "drop" or w.cmdKind == "sacrifice" then w.record.floor = true end
  end
  self:log("STOP", "invclean stop")
  self:finish(job, "stopped")
  return true
end

function Ex:shutdown() self:stop(); self:cancelAllTimers() end

---------------------------------------------------------------------------
-- Results.

local function idOf(t) return actions.idString(t and t.id) or "?" end

-- Plain lines describing a finished run.
function M.summary(result)
  local out = {}
  local function add(s) out[#out + 1] = s end
  local sold, gold, refused, disposed, kept, skipped, unconfirmed = {}, 0, {}, {}, {}, {}, {}
  local soldGold, disposedGold = 0, 0
  for _, r in ipairs(result.records) do
    local name = r.target and r.target.name or (r.item and r.item.name) or "?"
    local label = name .. " (id " .. idOf(r.target or r.item) .. ")"
    if r.status == "sold" then
      sold[#sold + 1] = label .. " for " .. tostring(r.gold) .. " gold"
      gold = gold + (tonumber(r.gold) or 0)
      soldGold = soldGold + (tonumber(r.gold) or 0)
    elseif r.status == "refused" then refused[#refused + 1] = label .. ": " .. tostring(r.keeper) .. " is not interested"
    elseif r.status == "disposed" then
      local note = ""
      if r.crumbled then note = ": crumbled into dust when dropped"
      elseif r.gold then note = ": sacrificed for " .. tostring(r.gold) .. " gold" end
      disposed[#disposed + 1] = label .. note
      gold = gold + (tonumber(r.gold) or 0)
      disposedGold = disposedGold + (tonumber(r.gold) or 0)
    elseif r.status == "kept" then kept[#kept + 1] = label
    elseif r.status == "skipped" then skipped[#skipped + 1] = label .. ": " .. tostring(r.reason)
    else
      local s = label .. ": " .. tostring(r.reason)
      if r.floor then
        s = s .. (r.dropped and " -- DROPPED, it may still be on the floor (check `look`)"
          or " -- it may have been dropped (check `look` and `inv`)")
      end
      unconfirmed[#unconfirmed + 1] = s
    end
  end
  local function list(title, t)
    if #t == 0 then return end
    add(title)
    for _, s in ipairs(t) do add("  " .. s) end
  end
  if #sold > 0 then list(string.format("Sold %d item%s for %d gold:", #sold, #sold == 1 and "" or "s", soldGold), sold) end
  list("Refused by the shop (" .. #refused .. "; kept as REFUSED, another shop may buy them):", refused)
  list(disposedGold > 0 and ("Dropped and sacrificed (" .. disposedGold .. " gold):") or "Dropped and sacrificed:", disposed)
  list("Kept:", kept)
  list("Skipped (failed the check right before sending; nothing sent):", skipped)
  list("NOT CONFIRMED:", unconfirmed)
  if result.anomaly then
    add("Stopped: " .. tostring(result.anomaly.reason)
      .. (result.anomaly.cmd and (" after '" .. result.anomaly.cmd .. "'") or "") .. ". Raw reply:")
    if #(result.anomaly.lines or {}) == 0 then add("  (no reply lines)") end
    for _, l in ipairs(result.anomaly.lines or {}) do add("  | " .. l) end
  elseif result.status == "stopped" then
    add("Stopped by invclean stop.")
  end
  if #result.notSent > 0 then
    add("Not sent (" .. #result.notSent .. "):")
    for _, t in ipairs(result.notSent) do add("  " .. tostring(t.name) .. " (id " .. idOf(t) .. ")") end
  end
  if #out == 0 then add("Nothing was done.") end
  return out, gold
end

-- After a run, compare with a fresh scan: items that should be gone but are
-- still carried, keeps that did not take. Plain lines (empty when all good).
function M.verify(result, freshScan)
  local out = {}
  local present = {}
  for _, item in ipairs(freshScan and freshScan.inventory or {}) do
    present[actions.idString(item.id) or ""] = item
  end
  for _, r in ipairs(result.records) do
    local id = idOf(r.target or r.item)
    local now = present[id]
    local name = r.target and r.target.name or "?"
    if (r.status == "sold" or r.status == "disposed") and now then
      out[#out + 1] = string.format("%s (id %s) was supposed to be gone but is still in the inventory", name, id)
    elseif r.status == "kept" and not (now and now.flags and now.flags.K) then
      out[#out + 1] = string.format("%s (id %s) does not show the K flag", name, id)
    elseif r.floor and not now then
      out[#out + 1] = string.format("%s (id %s) is not in the inventory: it may be on the floor (check `look`)", name, id)
    end
  end
  return out
end

return M
