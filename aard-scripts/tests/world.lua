-- A virtual-time fake game for engine tests. Lua 5.1.
--
--   local w = world.new{ responses = { invdata = "text" or function(cmd) end }, config = {...} }
--   w.engine                    an aard.engine wired to this world
--   w:line(text) / w:lines(text)  lines from the game (through engine:feed)
--   w:run([untilT])             fire timers in time order
--   w.sent                      every command sent (through a strict gate)
--   w.screen                    { line, action, texts } per line fed
--   w.said                      lines the engine printed for the user
--   w.drift                     text appended to drift.log
local util = require("aard.util")
local configmod = require("aard.config")
local engine = require("aard.engine")
local sender = require("aard.sender")

local M = {}

M.PROMPT = "[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] > "

function M.new(opts)
  opts = opts or {}
  local w = { now = opts.start or 1000000, seq = 0, queue = {}, sent = {}, screen = {}, said = {},
    drift = {}, refused = {}, responses = opts.responses or {}, latency = opts.latency or 0.1 }
  local cfg = configmod.defaults()
  for k, v in pairs(opts.config or {}) do cfg[k] = v end
  w.config = cfg
  w.clock = function() return w.now end
  w.timer = function(sec, fn)
    w.seq = w.seq + 1
    w.queue[w.seq] = { at = w.now + sec, fn = fn, seq = w.seq }
    return w.seq
  end
  w.cancelTimer = function(h) w.queue[h] = nil end
  w.send = function(cmd)
    if not sender.isAllowed(cmd) then
      w.refused[#w.refused + 1] = cmd
      return false
    end
    w.sent[#w.sent + 1] = cmd
    local resp = w.responses[cmd]
    if type(resp) == "function" then resp = resp(cmd, w) end
    if resp then
      w.timer(w.latency, function()
        for _, l in ipairs(util.toLines(resp)) do w:line(l) end
      end)
    end
    return true
  end
  w.others = opts.others or {}
  w.engine = engine.new{
    config = cfg, clock = w.clock, timer = w.timer, cancelTimer = w.cancelTimer, send = w.send,
    say = function(s) w.said[#w.said + 1] = s end,
    appendDrift = function(s) w.drift[#w.drift + 1] = s end,
    otherPackages = function() return w.others end,
  }
  function w:line(text)
    local d = self.engine:feed(text)
    self.screen[#self.screen + 1] = { line = text, action = d.action, texts = d.texts }
    return d
  end
  function w:lines(text)
    for _, l in ipairs(util.toLines(text)) do self:line(l) end
  end
  function w:run(untilT)
    while true do
      local best
      for _, e in pairs(self.queue) do
        if not best or e.at < best.at or (e.at == best.at and e.seq < best.seq) then best = e end
      end
      if not best or (untilT and best.at > untilT) then
        if untilT and self.now < untilT then self.now = untilT end
        return
      end
      self.queue[best.seq] = nil
      if best.at > self.now then self.now = best.at end
      best.fn()
    end
  end
  function w:advance(sec) self:run(self.now + sec) end
  function w:saidText() return table.concat(self.said, "\n") end
  return w
end

-- A block of rows as the game sends it.
function M.block(tag, rows, closeTag)
  local out = { tag }
  for _, r in ipairs(rows) do out[#out + 1] = r end
  out[#out + 1] = closeTag or "{/invdata}"
  out[#out + 1] = ""
  out[#out + 1] = M.PROMPT
  return table.concat(out, "\n")
end

-- The block lines between `open` and its closing tag in a fixture text
-- (first occurrence after `after`, a plain string, when given).
function M.extract(text, open, close, after)
  local lines = util.toLines(text)
  local out, inside, armed = {}, false, after == nil
  for _, l in ipairs(lines) do
    if not armed and string.find(l, after, 1, true) then armed = true end
    if armed then
      if not inside and string.find(l, open, 1, true) then
        inside = true
        out[#out + 1] = open
      elseif inside then
        out[#out + 1] = l
        if l == close then return table.concat(out, "\n") end
      end
    end
  end
  return nil
end

return M
