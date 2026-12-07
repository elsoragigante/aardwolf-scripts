-- Virtual-time transport for scan tests. Lua 5.1.
--
--   local m = mock.new{ responses = { ["eqdata"] = "text", ... }, latency = 0.1 }
--   m.target = scanner           -- anything with :feed(line)
--   scanner = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer, clock = m.clock }
--   m:run()                      -- process timers until none are left
--
-- A response is delivered `latency` seconds after its command is sent, all
-- lines at once. m.fed logs every delivered line: { line, consumed, hide }.
-- m.overlap counts sends made while an earlier response was still undelivered.
local util = require("inveq.util")

local M = {}

M.PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

function M.new(opts)
  opts = opts or {}
  local m = {
    now = 0,
    queue = {},
    seq = 0,
    sent = {},
    fed = {},
    responses = opts.responses or {},
    latency = opts.latency or 0.1,
    outstanding = 0,
    overlap = 0,
  }
  m.clock = function() return m.now end
  m.timer = function(seconds, fn)
    m.seq = m.seq + 1
    local t = { at = m.now + seconds, fn = fn, seq = m.seq }
    m.queue[#m.queue + 1] = t
    return t
  end
  m.cancelTimer = function(t) t.cancelled = true end
  m.deliver = function(line)
    local consumed, hide = false, false
    if m.target then consumed, hide = m.target:feed(line) end
    m.fed[#m.fed + 1] = { line = line, consumed = consumed, hide = hide }
  end
  m.send = function(cmd)
    if m.outstanding > 0 then m.overlap = m.overlap + 1 end
    m.sent[#m.sent + 1] = { cmd = cmd, at = m.now }
    local resp = m.responses[cmd]
    if resp == nil then return end
    m.outstanding = m.outstanding + 1
    m.timer(m.latency, function()
      m.outstanding = m.outstanding - 1
      for _, line in ipairs(util.toLines(resp)) do m.deliver(line) end
    end)
  end
  -- Run due timers in time order. until_ (optional): stop once now > until_.
  function m:run(until_)
    while true do
      local best, bi
      for i, t in ipairs(self.queue) do
        if not best or t.at < best.at or (t.at == best.at and t.seq < best.seq) then
          best, bi = t, i
        end
      end
      if not best or (until_ and best.at > until_) then
        if until_ and self.now < until_ then self.now = until_ end
        return
      end
      table.remove(self.queue, bi)
      if best.at > self.now then self.now = best.at end
      if not best.cancelled then best.fn() end
    end
  end
  function m:sentCommands()
    local out = {}
    for i, s in ipairs(self.sent) do out[i] = s.cmd end
    return out
  end
  return m
end

-- A compare block with no candidates, for a worn item.
function M.noneBlock(item)
  local name = string.sub(item.name, 1, 30)
  local row = string.format("%-15s %3d %-30s %10s %7d",
    "** This Item **", item.level, name, tostring(item.id), 0)
  local dash = "--------------- --- ------------------------------ ---------- -------"
  return table.concat({
    "Comparing worn '" .. item.name .. "' to worn/inventory items:",
    "",
    "Wear Location   Lvl Item Description               Object Id    Score",
    dash,
    row,
    dash,
    "No matching items found.",
    "",
    M.PROMPT,
  }, "\n")
end

return M
