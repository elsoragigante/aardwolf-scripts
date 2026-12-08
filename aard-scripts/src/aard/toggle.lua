-- aard.toggle: the `invmon` toggle handshake. Lua 5.1, no Mudlet APIs.
--
-- `invmon` flips the setting and the reply says the NEW state:
--   "You will now see inventory update tags."       -> on
--   "You will no longer see inventory update tags." -> off
-- To reach a wanted state: send `invmon`, read the reply; if it reports the
-- other state, send `invmon` once more. No recognizable reply within the
-- timeout: wanting "on" ends in "noevents" (the model still works but goes
-- stale after modelMaxAgeSec); wanting "off" ends in "unknown".
--
--   local t = toggle.new{ send, timer, cancelTimer, timeout = 5,
--                         onState = function(state, why) end }
--   t:set("on", function(ok, state, why) end)
--   t:feedText(bodyWithoutPrompt) -> "ours" | "seen" | nil
--   t.state : "unknown" | "on" | "off" | "noevents"
local util = require("aard.util")

local M = {}

M.ON_TEXT = "You will now see inventory update tags."
M.OFF_TEXT = "You will no longer see inventory update tags."

function M.replyState(text)
  local t = util.trim(text)
  if t == M.ON_TEXT then return "on" end
  if t == M.OFF_TEXT then return "off" end
  return nil
end

local T = {}
T.__index = T

function M.new(opts)
  return setmetatable({
    send = assert(opts.send, "toggle.new: send is required"),
    timer = opts.timer,
    cancelTimerFn = opts.cancelTimer,
    timeout = opts.timeout or 5,
    onState = opts.onState,
    state = "unknown",
    pending = nil,
  }, T)
end

function T:isPending() return self.pending ~= nil end

function T:setState(state, why)
  local old = self.state
  self.state = state
  if self.onState and old ~= state then pcall(self.onState, state, why) end
end

function T:finish(ok, why)
  local p = self.pending
  if not p then return end
  self.pending = nil
  if p.handle ~= nil and self.cancelTimerFn then pcall(self.cancelTimerFn, p.handle) end
  if p.cb then pcall(p.cb, ok, self.state, why) end
end

function T:sendOnce()
  local p = self.pending
  p.tries = p.tries + 1
  if p.handle ~= nil and self.cancelTimerFn then pcall(self.cancelTimerFn, p.handle) end
  p.handle = nil
  if not self.send("invmon") then
    return self:finish(false, "send refused")
  end
  if self.timer then
    local mine = p
    p.handle = self.timer(self.timeout, function()
      if self.pending ~= mine then return end
      if mine.want == "on" then
        self:setState("noevents", "no reply to invmon")
      else
        self:setState("unknown", "no reply to invmon")
      end
      self:finish(false, "timeout")
    end)
  end
end

-- Reach `want` ("on" | "off"). cb(ok, state, why) runs exactly once.
function T:set(want, cb)
  if self.pending then
    if cb then pcall(cb, false, self.state, "busy") end
    return false
  end
  self.pending = { want = want, tries = 0, cb = cb }
  self:sendOnce()
  return true
end

-- A line's text (prompt removed). "ours": the reply to our own send (safe to
-- hide); "seen": the user toggled it themselves (state updated, keep it on
-- screen); nil: not a toggle reply.
function T:feedText(text)
  local got = M.replyState(text)
  if not got then return nil end
  local p = self.pending
  if not p then
    self:setState(got, "typed")
    return "seen"
  end
  self:setState(got, "reply")
  if got == p.want then
    self:finish(true, "reply")
  elseif p.tries < 2 then
    self:sendOnce()
  else
    self:finish(false, "the toggle answered '" .. got .. "' twice")
  end
  return "ours"
end

function T:reset()
  if self.pending then self:finish(false, "reset") end
  self.state = "unknown"
end

return M
