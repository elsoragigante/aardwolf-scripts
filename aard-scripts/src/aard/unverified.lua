-- aard.unverified: samples of {invmon} actions that have no real capture
-- yet, with the two lines before and after each, for the user to paste back
-- (docs/mudlet.md). Lua 5.1, no Mudlet APIs: the writer is injected.
--
--   local u = unverified.new{ write = function(text) end, clock = fn,
--                             codes = { 3, 7, 9, 10, 11, 12 }, max = 5 }
--   u:line(rawLine, events)   every incoming line, with its parsed tags
--   u:flush()                 write samples still waiting for their after-lines
--
-- At most `max` samples per action code per session (a new package load is a
-- new session). Writing never throws; a failing writer is ignored.
local M = {}

M.CODES = { 3, 7, 9, 10, 11, 12 }
M.MAX = 5
M.CONTEXT = 2

local U = {}
U.__index = U

function M.new(o)
  o = o or {}
  local u = setmetatable({}, U)
  u.write = o.write
  u.clock = o.clock or os.time
  u.max = o.max or M.MAX
  u.codes = {}
  for _, c in ipairs(o.codes or M.CODES) do u.codes[c] = true end
  u.counts = {}
  u.recent = {}     -- the last CONTEXT lines
  u.open = {}       -- samples waiting for their after-lines
  return u
end

function M.format(sample, now)
  local out = { string.format("=== %s  {invmon} action %d (no real capture yet)",
    os.date("%Y-%m-%d %H:%M:%S", math.floor(tonumber(now) or 0)), sample.code) }
  for _, l in ipairs(sample.before) do out[#out + 1] = "    " .. l end
  out[#out + 1] = ">>> " .. sample.line
  for _, l in ipairs(sample.after) do out[#out + 1] = "    " .. l end
  return table.concat(out, "\n") .. "\n"
end

function U:emit(sample)
  if self.write then pcall(self.write, M.format(sample, self.clock())) end
end

function U:line(line, events)
  line = tostring(line or "")
  -- Lines after a sample (a tag line may itself be an after-line).
  local still = {}
  for _, s in ipairs(self.open) do
    s.after[#s.after + 1] = line
    if #s.after >= M.CONTEXT then self:emit(s) else still[#still + 1] = s end
  end
  self.open = still
  for _, ev in ipairs(events or {}) do
    if ev.kind == "invmon" and self.codes[ev.action] then
      local n = self.counts[ev.action] or 0
      if n < self.max then
        self.counts[ev.action] = n + 1
        local before = {}
        for i, l in ipairs(self.recent) do before[i] = l end
        self.open[#self.open + 1] = { code = ev.action, line = line, before = before, after = {} }
      end
    end
  end
  self.recent[#self.recent + 1] = line
  while #self.recent > M.CONTEXT do table.remove(self.recent, 1) end
end

function U:flush()
  for _, s in ipairs(self.open) do self:emit(s) end
  self.open = {}
end

return M
