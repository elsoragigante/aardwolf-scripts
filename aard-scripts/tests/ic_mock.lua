-- Ported from aard-invclean 0.5.0 (tests/mock.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); nothing else changed.
-- Virtual-time transport for scan tests (adapted from aard-inveq). Lua 5.1.
--
--   local m = mock.new{ responses = { ["invdata"] = "text", ... }, latency = 0.1 }
--   local scanner = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
--                             clock = m.clock }
--   m.target = scanner           -- anything with :feed(line)
--   m:run()                      -- process timers until none are left
--
-- A response is delivered `latency` seconds after its command is sent, one
-- line at a time. m.fed logs every delivered line: { line, consumed, hide }.
local util = require("aard.ic_util")

local M = {}

M.PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

function M.new(opts)
  opts = opts or {}
  local m = { now = 0, queue = {}, seq = 0, sent = {}, fed = {},
    responses = opts.responses or {}, latency = opts.latency or 0.1 }
  m.clock = function() return m.now end
  local function add(at, fn)
    m.seq = m.seq + 1
    m.queue[m.seq] = { at = at, fn = fn, seq = m.seq }
    return m.seq
  end
  m.timer = function(seconds, fn) return add(m.now + seconds, fn) end
  m.cancelTimer = function(h) m.queue[h] = nil end
  m.send = function(cmd)
    m.sent[#m.sent + 1] = cmd
    local resp = m.responses[cmd]
    if type(resp) == "function" then resp = resp(cmd) end
    if resp then
      add(m.now + m.latency, function()
        for _, line in ipairs(util.toLines(resp)) do
          local consumed, hide = m.target:feed(line)
          m.fed[#m.fed + 1] = { line = line, consumed = consumed, hide = hide }
        end
      end)
    end
  end
  function m:run()
    while true do
      local best
      for _, e in pairs(self.queue) do
        if not best or e.at < best.at or (e.at == best.at and e.seq < best.seq) then best = e end
      end
      if not best then return end
      self.queue[best.seq] = nil
      if best.at > self.now then self.now = best.at end
      best.fn()
    end
  end
  return m
end

return M
