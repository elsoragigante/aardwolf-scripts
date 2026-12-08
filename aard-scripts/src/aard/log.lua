-- aard.log: an in-memory ring of debug/info/warn lines. Lua 5.1, no Mudlet
-- APIs. A sink (the glue's printer) sees each entry when `debug` is on, and
-- always for "warn".
--
--   local log = aardlog.new{ clock = os.time, size = 200, sink = function(level, text) end }
--   log:add("debug", "sent invdata")
--   log.debug = true
--   log:recent(20) -> { { at, level, text }, ... } oldest first
local M = {}

local Log = {}
Log.__index = Log

function M.new(opts)
  opts = opts or {}
  return setmetatable({
    clock = opts.clock or os.time,
    size = opts.size or 200,
    sink = opts.sink,
    debug = false,
    entries = {},
  }, Log)
end

function Log:add(level, text)
  local e = { at = self.clock(), level = level, text = tostring(text) }
  self.entries[#self.entries + 1] = e
  if #self.entries > self.size then table.remove(self.entries, 1) end
  if self.sink and (self.debug or level == "warn") then
    pcall(self.sink, level, e.text)
  end
end

function Log:recent(n)
  local out = {}
  local from = math.max(1, #self.entries - (n or #self.entries) + 1)
  for i = from, #self.entries do out[#out + 1] = self.entries[i] end
  return out
end

return M
