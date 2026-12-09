-- Ported from aard-invclean 0.5.0 (tests/test_actionlog.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.actionlog (actions.log, unknown-replies.txt, rotation).
local T = require("testlib")
local actionlog = require("aard.ic_actionlog")

local dir = T.root .. "/build/test-actionlog"
os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

T.test("actions.log: timestamped lines, newlines flattened, tail", function(c)
  local log = actionlog.new{ path = dir .. "/a.log", unknownPath = dir .. "/u.txt", now = function() return 0 end }
  c.eq(log:write("SEND", "sell 4001833296"), true)
  log:write("RECV", "You sell a ball to Xena for 1 gold.\nsell all")
  local text = read(dir .. "/a.log")
  local stamp = os.date("%Y-%m-%d %H:%M:%S", 0)
  c.eq(text, "[" .. stamp .. "] SEND sell 4001833296\n[" .. stamp .. "] RECV You sell a ball to Xena for 1 gold. sell all\n")
  c.eq(actionlog.tail(dir .. "/a.log", 1), { "[" .. stamp .. "] RECV You sell a ball to Xena for 1 gold. sell all" })
  c.eq(#actionlog.tail(dir .. "/a.log", 20), 2)
  c.eq(actionlog.tail(dir .. "/missing.log", 20), nil)
end)

T.test("actions.log: rotates to actions.log.1 at the size limit", function(c)
  local path = dir .. "/r.log"
  local log = actionlog.new{ path = path, maxBytes = 200 }
  for i = 1, 20 do log:write("SEND", "sell " .. (4001833200 + i)) end
  local size = #read(path)
  c.truthy(size < 200 + 60, "current file stays near the limit: " .. size)
  local old = read(path .. ".1")
  c.truthy(old and #old >= 200, "previous part kept")
  c.truthy(string.find(read(path), "sell 4001833220", 1, true), "newest line in the current file")
  c.eq(actionlog.MAX_BYTES, 200 * 1024)
end)

T.test("unknown-replies.txt: command, reason and the raw lines", function(c)
  local log = actionlog.new{ path = dir .. "/x.log", unknownPath = dir .. "/unknown.txt", now = function() return 0 end }
  log:unknown("sacrifice 3887166067", { "Gaia frowns upon your offering." }, "unrecognized reply")
  log:unknown("sell 1", {}, "no reply within 3 s")
  local text = read(dir .. "/unknown.txt")
  c.truthy(string.find(text, "after: sacrifice 3887166067  (unrecognized reply)\nGaia frowns upon your offering.\n", 1, true), text)
  c.truthy(string.find(text, "after: sell 1  (no reply within 3 s)\n(no reply lines)\n", 1, true), text)
end)
