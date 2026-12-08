-- invclean.scan with a virtual-time transport.
local T = require("testlib")
local scan = require("invclean.scan")
local mock = require("mock")

local PROMPT = mock.PROMPT

-- Each response is a whole fixture file, noise included: the capture picks
-- the block it waits for out of it.
local function responses()
  return {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
end

local function newScanner(m, cfg)
  local s = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
    clock = m.clock, config = cfg or { timeout = 5, sendDelay = 0.25, promptPattern = "^%[%d+/%d+hp .-%] >" } }
  m.target = s
  return s
end

T.test("scan: invdata, keyring data, then each container, in order", function(c)
  local m = mock.new{ responses = responses() }
  local s = newScanner(m)
  local result
  c.eq(s:scan(function(r) result = r end), true)
  c.eq({ s:scan(function() end) }, { false, "a scan is already running" })
  m:run()
  c.eq(m.sent, { "invdata", "keyring data", "invdata 3887193971" })
  c.eq(result.sent, m.sent)
  c.eq(result.status, "ok")
  c.eq(#result.inventory, 12)
  c.eq(#result.keys, 6)
  c.eq(#result.containers, 1)
  c.eq(result.containers[1].item.id, 3887193971)
  c.eq(result.containers[1].status, "ok")
  c.eq(#result.containers[1].items, 6)
  c.eq(result.errors, {})
  c.eq(s:isRunning(), false)
end)

T.test("scan: sends are paced and never overlap", function(c)
  local m = mock.new{ responses = responses(), latency = 0.05 }
  local times = {}
  local send = m.send
  m.send = function(cmd) times[#times + 1] = m.now; send(cmd) end
  local s = newScanner(m)
  s:scan(function() end)
  m:run()
  c.eq(#times, 3)
  for i = 2, #times do c.truthy(times[i] - times[i - 1] >= 0.25 - 1e-9, "paced " .. i) end
end)

T.test("scan: keyring timeout is an error, containers still read", function(c)
  local r = responses()
  r["keyring data"] = nil
  local m = mock.new{ responses = r }
  local s = newScanner(m)
  local result
  s:scan(function(x) result = x end)
  m:run()
  c.eq(result.status, "ok")
  c.eq(result.keys, nil)
  c.eq(result.errors, { "keyring data: timeout" })
  c.eq(#result.containers[1].items, 6)
end)

T.test("scan: invdata timeout fails the scan", function(c)
  local m = mock.new{ responses = {} }
  local s = newScanner(m)
  local result
  s:scan(function(x) result = x end)
  m:run()
  c.eq(result.status, "failed")
  c.eq(result.errors, { "invdata: timeout" })
  c.eq(m.sent, { "invdata" })
end)

T.test("scan: container timeout recorded per container", function(c)
  local r = responses()
  r["invdata 3887193971"] = nil
  local m = mock.new{ responses = r }
  local s = newScanner(m)
  local result
  s:scan(function(x) result = x end)
  m:run()
  c.eq(result.containers[1].status, "timeout")
  c.eq(result.errors, { "invdata 3887193971: timeout" })
end)

T.test("scan: stop mid-way sends nothing more", function(c)
  local m = mock.new{ responses = responses() }
  local s = newScanner(m)
  local result
  s:scan(function(x) result = x end)
  -- Deliver the invdata reply only, then stop before keyring data is sent.
  local delivered = false
  while not delivered do
    local best
    for _, e in pairs(m.queue) do if not best or e.at < best.at then best = e end end
    m.queue[best.seq] = nil
    m.now = best.at
    best.fn()
    delivered = s.capture:isPending() == false and result == nil and #m.sent == 1
  end
  c.eq(s:stop(), true)
  m:run()
  c.eq(result.status, "stopped")
  c.eq(m.sent, { "invdata" })
  c.eq(s:stop(), false)
end)

T.test("scan: a large container id is sent in full", function(c)
  local m = mock.new{ responses = {
    ["invdata"] = "{invdata}\n4294967295,,a sack,1,11,0,-1,-1\n{/invdata}",
    ["keyring data"] = "{keyring}\n{/keyring}",
    ["invdata 4294967295"] = "{invdata 4294967295}\n{/invdata}",
  } }
  local s = newScanner(m)
  local result
  s:scan(function(x) result = x end)
  m:run()
  c.eq(m.sent[3], "invdata 4294967295")
  c.eq(result.keys, {})
  c.eq(result.containers[1].items, {})
end)
