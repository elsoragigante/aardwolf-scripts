-- Ported from aard-invclean 0.5.0 (tests/test_capture.lua), Session C: requires
-- renamed; aard.ic_capture is the deep scan's capture (invdetails), unchanged.
-- invclean.capture: the line machine.
local T = require("testlib")
local capture = require("aard.ic_capture")
local util = require("aard.ic_util")

local PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

local function feedAll(m, text)
  local log = {}
  for _, line in ipairs(util.toLines(text)) do
    local consumed, hide = m:feed(line)
    log[#log + 1] = { line = line, consumed = consumed, hide = hide }
  end
  return log
end

T.test("invdata block from fixture 01; other lines untouched", function(c)
  local m = capture.new()
  local done
  m:expect("invdata", { onDone = function(r) done = r end })
  local log = feedAll(m, T.fixture("01_batch_listing.txt"))
  c.eq(done.status, "ok")
  c.eq(#done.items, 12)
  c.eq(log[1].consumed, false, "command echo not consumed")
  c.eq(log[10].line, "{invdata}")
  c.eq({ log[10].consumed, log[10].hide }, { true, true })
  c.eq({ log[23].consumed, log[23].hide }, { true, true }, "closing tag")
  c.eq({ log[24].consumed, log[24].hide }, { true, true }, "blank line after the block")
  c.eq(log[25].consumed, false, "prompt line with keyring list")
  c.eq(log[34].consumed, false, "keyring tag not wanted now")
  c.eq(m:isPending(), false)
end)

T.test("keyring block whose tag follows a prompt", function(c)
  local m = capture.new()
  local done
  m:expect("keyring", { onDone = function(r) done = r end })
  local log = feedAll(m, T.fixture("01_batch_listing.txt"))
  c.eq(done.status, "ok")
  c.eq(#done.items, 6)
  c.eq(log[10].consumed, false, "invdata block skipped")
  c.eq(log[11].consumed, false, "invdata rows skipped before the keyring tag")
  c.eq({ log[34].consumed, log[34].hide }, { true, false }, "prompt + tag: consumed, not hidden")
  c.eq(done.lines[1], "{keyring}")
  c.eq(done.items[1].timer, 1194215)
end)

T.test("container block: only the matching id", function(c)
  local m = capture.new()
  local done
  m:expect("invdata", { containerId = 3887193971, onDone = function(r) done = r end })
  feedAll(m, "{invdata}\n1,,x,1,1,0,-1,-1\n{/invdata}\n" .. T.fixture("02_batch_details.txt"))
  c.eq(done.status, "ok")
  c.eq(#done.items, 6)
  c.eq(done.containerId, 3887193971)
  c.eq(done.items[1].containerId, 3887193971)

  local m2 = capture.new()
  m2:expect("invdata", { containerId = 1 })
  feedAll(m2, T.fixture("02_batch_details.txt"))
  c.eq(m2:isPending(), true, "other container's block ignored")
  c.eq(m2:timeout().status, "timeout")
end)

T.test("top-level request ignores a container block", function(c)
  local m = capture.new()
  m:expect("invdata", {})
  feedAll(m, T.fixture("02_batch_details.txt"))
  c.eq(m:isPending(), true)
end)

T.test("stray lines inside a block stay on screen", function(c)
  local m = capture.new()
  local done
  m:expect("invdata", { onDone = function(r) done = r end })
  local log = feedAll(m, "{invdata}\n1,,a,1,1,0,-1,-1\nBob tells you 'hi'\n" .. PROMPT
    .. "\n2,,b,1,1,0,-1,-1\n{/invdata}")
  c.eq(#done.items, 2)
  c.eq(log[3].consumed, false)
  c.eq(log[4].consumed, false)
end)

T.test("busy, unknown kind, timeout, tick, cancel", function(c)
  local now = 0
  local m = capture.new{ clock = function() return now end, timeout = 2 }
  c.eq({ m:expect("eqdata") }, { nil, "unknown kind" })
  local id = m:expect("keyring")
  c.eq({ m:expect("keyring") }, { nil, "busy" })
  c.eq(m:timeout(id + 1), nil, "wrong id ignored")
  now = 1
  c.eq(m:tick(), nil)
  now = 2
  c.eq(m:tick().status, "timeout")
  m:expect("keyring")
  c.eq(m:cancel().status, "cancelled")
  c.eq(m:wantsLines(), false)
  c.eq({ m:feed("{keyring}") }, { false, false })
end)
