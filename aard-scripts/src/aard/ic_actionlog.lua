-- aard.ic_actionlog (ported from aard-invclean 0.5.0, invclean.actionlog): append-only logs of what the package sent and what the
-- game replied. Lua 5.1, no Mudlet APIs (plain io/os).
--
--   local log = actionlog.new{ path = ".../actions.log",
--     unknownPath = ".../unknown-replies.txt", now = function() return epoch end,
--     maxBytes = 200 * 1024 }
--   log:write("SEND", "sell 4001833296")     -- "[2026-12-08 14:03:11] SEND sell 4001833296"
--   log:unknown("sacrifice 123", { "line", ... }, "why")
--   actionlog.tail(path, 20) -> { line, ... }
--
-- When actions.log exceeds maxBytes it is renamed to actions.log.1 (the
-- previous .1 is removed) and a new file is started. Errors writing are
-- returned, never thrown.
local M = {}

M.MAX_BYTES = 200 * 1024

local L = {}
L.__index = L

function M.new(opts)
  return setmetatable({
    path = opts.path, unknownPath = opts.unknownPath,
    now = opts.now or os.time, maxBytes = opts.maxBytes or M.MAX_BYTES,
  }, L)
end

function L:stamp()
  return os.date("%Y-%m-%d %H:%M:%S", math.floor(tonumber(self.now()) or 0))
end

local function size(path)
  local f = io.open(path, "rb")
  if not f then return 0 end
  local n = f:seek("end")
  f:close()
  return n or 0
end

function L:rotate()
  if size(self.path) >= self.maxBytes then
    os.remove(self.path .. ".1")
    os.rename(self.path, self.path .. ".1")
    return true
  end
  return false
end

function L:write(kind, text)
  if not self.path then return nil, "no path" end
  self:rotate()
  local f, err = io.open(self.path, "a")
  if not f then return nil, tostring(err) end
  text = string.gsub(tostring(text or ""), "[\r\n]", " ")
  f:write(string.format("[%s] %s %s\n", self:stamp(), kind, text))
  f:close()
  return true
end

function L:unknown(cmd, lines, why)
  if not self.unknownPath then return nil, "no path" end
  local f, err = io.open(self.unknownPath, "a")
  if not f then return nil, tostring(err) end
  f:write(string.format("=== %s  after: %s  (%s)\n", self:stamp(), tostring(cmd), tostring(why or "unrecognized")))
  for _, l in ipairs(lines or {}) do f:write(tostring(l), "\n") end
  if #(lines or {}) == 0 then f:write("(no reply lines)\n") end
  f:close()
  return true
end

function M.tail(path, n)
  local f = io.open(path, "r")
  if not f then return nil end
  local all = {}
  for l in f:lines() do all[#all + 1] = l end
  f:close()
  local out = {}
  for i = math.max(1, #all - n + 1), #all do out[#out + 1] = all[i] end
  return out
end

return M
