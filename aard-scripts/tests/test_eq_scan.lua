-- aard-inveq's inveq.scan tests, ported onto aard.eq_scan (Session B).
-- Setup change: eqdata and invdata now come from the model (aard.eq), so
-- the sweep sends only wearable and the compares. startScan() below plays
-- aard.eq's part: the occupied slots from the eqdata fixture, the wearable
-- cache. The expectations are aard-inveq's, minus the eqdata/invdata sends.
local T = require("testlib")
local scan = require("aard.eq_scan")
local itemdata = require("aard.eq_itemdata")
local wearable = require("aard.eq_wearable")
local mock = require("eqmock")

local PROMPT = mock.PROMPT
local REAL = { "head", "torso", "body", "waist", "arms", "legs", "feet", "neck1", "second",
  "lear", "lwrist", "lfinger", "medal1" }

local function withPrompt(text)
  if not string.find(text, "%] > %s*$") then text = text .. "\n" .. PROMPT end
  return text
end

-- Responses for every command a scan sends: real fixtures where they exist,
-- a synthesized "none" block for other occupied slots.
local function responses()
  local r = {
    wearable = withPrompt(T.fixture("from-inveq/wearable.txt")),
    eqdata = withPrompt(T.fixture("from-inveq/eqdata.txt")),
    invdata = withPrompt(T.fixture("from-inveq/invdata.txt")),
  }
  local wear = wearable.parse(T.fixture("from-inveq/wearable.txt"))
  local eq = itemdata.parseEqdata(T.fixture("from-inveq/eqdata.txt"), wear)
  for slot, item in pairs(eq.bySlot) do
    r["compare " .. slot .. " wearable"] = mock.noneBlock(item)
  end
  for _, slot in ipairs(REAL) do
    r["compare " .. slot .. " wearable"] = T.fixture("from-inveq/compare_" .. slot .. "_wearable.txt")
  end
  return r
end

local CONFIG = {
  timeout = 5, sendDelay = 0.25, ignore = { "sleeping" },
  promptPattern = "^%[%d+/%d+hp .-%] >",
}

local function setup(resp)
  local m = mock.new{ responses = resp or responses() }
  local s = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
    clock = m.clock, config = CONFIG }
  m.target = s
  return m, s
end

local function startScan(s, opts)
  opts = opts or {}
  if opts.refresh then s.testWearable = nil end
  local ignore = {}
  for _, k in ipairs(opts.ignore or CONFIG.ignore) do ignore[k] = true end
  local box = {}
  local ok, why = s:sweep({
    wearable = s.testWearable,
    slotsFor = function(w)
      local eq = itemdata.parseEqdata(T.fixture("from-inveq/eqdata.txt"), w)
      local out = {}
      for _, slot in ipairs(w.order) do
        if eq.bySlot[slot] and not ignore[slot] then out[#out + 1] = slot end
      end
      return out
    end,
  }, function(r)
    box.result = r
    box.calls = (box.calls or 0) + 1
    if r.status == "ok" then
      s.testWearable = r.wearable
      r.eqdata = itemdata.parseEqdata(T.fixture("from-inveq/eqdata.txt"), r.wearable)
      r.invdata = itemdata.parseInvdata(T.fixture("from-inveq/invdata.txt"), r.wearable)
    end
  end)
  box.ok, box.why = ok, why
  return box
end

T.test("full scan from fixtures", function(c)
  local m, s = setup()
  m.deliver("You say 'before the scan'")
  local box = startScan(s)
  c.eq(box.ok, true)
  m:run()
  local r = box.result
  c.eq(box.calls, 1)
  c.eq(r.status, "ok")
  c.eq(#r.errors, 0)
  c.eq(#r.slots, 24, "occupied slots (quiver wear-loc 33 is not a slot)")
  c.eq(r.slots[1], "light")
  c.eq(r.slots[#r.slots], "float")
  c.eq(r.compares.body.candidates[1].id, 4000199195)
  c.eq(r.compares.body.worn.score, 10)
  c.eq(r.compares.head.worn.score, 25)
  c.eq(r.compares.waist.status, "none")
  c.eq(r.compares.neck1.candidates[1].wornInSlot, "neck2")
  c.eq(r.compares.lear.candidates[1].wornInSlot, "rear")
  c.eq(r.compares.medal1.status, "none")
  c.eq(r.compares.light.status, "none", "synthesized block")
  c.eq(r.compares.light.worn.id, 3984169368)
  c.eq(r.compares.second, nil, "nothing worn there, so not compared")
  c.truthy(r.invdata and #r.invdata.items > 10, "invdata kept")
  c.eq(r.wearable.slots.head.num, 1)

  local sent = m:sentCommands()
  c.eq(sent[1], "wearable")
  c.eq(sent[2], "compare light wearable")
  c.eq(sent[#sent], "compare float wearable")
  c.eq(#sent, 24 + 1)
  c.eq(m.overlap, 0, "never two requests in flight")
  for i = 2, #m.sent do
    c.truthy(m.sent[i].at - m.sent[i - 1].at >= 0.25 - 1e-9, "delay before " .. m.sent[i].cmd)
  end
  -- Lines: the gameplay line passed through; prompts never hidden.
  c.eq(m.fed[1].consumed, false)
  for _, e in ipairs(m.fed) do
    if string.find(e.line, "%[%d+/%d+hp") then
      c.eq(e.hide, false, "prompt hidden: " .. e.line)
    end
  end
  c.eq(s:isRunning(), false)
end)

T.test("second scan reuses the wearable table; refresh re-reads it", function(c)
  local m, s = setup()
  startScan(s); m:run()
  local n = #m.sent
  local box = startScan(s); m:run()
  c.eq(box.result.status, "ok")
  c.eq(box.result.wearableCached, true)
  c.eq(m.sent[n + 1].cmd, "compare light wearable")
  n = #m.sent
  box = startScan(s, { refresh = true }); m:run()
  c.eq(m.sent[n + 1].cmd, "wearable")
  c.eq(box.result.wearableCached, nil)
end)

T.test("a second scan is refused while one runs", function(c)
  local m, s = setup()
  local first = startScan(s)
  m:run(0.5)
  local second = startScan(s)
  c.eq(second.ok, false)
  c.eq(second.why, "a scan is already running")
  m:run()
  c.eq(first.result.status, "ok")
  c.eq(second.result, nil)
end)

T.test("a compare that never answers times out; the scan goes on", function(c)
  local resp = responses()
  resp["compare head wearable"] = nil
  local m, s = setup(resp)
  local box = startScan(s)
  m:run()
  local r = box.result
  c.eq(r.status, "ok")
  c.eq(r.compares.head.status, "timeout")
  c.eq(r.errors, { "compare head: timeout" })
  c.eq(r.compares.torso.worn.score > 0, true)
  c.eq(m.sent[#m.sent].cmd, "compare float wearable")
end)

T.test("wearable timing out fails the scan", function(c)
  local resp = responses()
  resp.wearable = nil
  local m, s = setup(resp)
  local box = startScan(s)
  m:run()
  c.eq(box.result.status, "failed")
  c.eq(box.result.errors, { "wearable: timeout" })
  c.eq(m.now, 5)
  c.eq(#m.sent, 1)
  c.eq(s:isRunning(), false)
end)

T.test("stop mid-scan aborts cleanly", function(c)
  local m, s = setup()
  local box = startScan(s)
  while #m.sent < 5 do m:run(m.now + 0.05) end
  c.eq(s:stop(), true)
  c.eq(box.result.status, "stopped")
  c.eq(box.calls, 1)
  local n = #m.sent
  m:run()
  c.eq(#m.sent, n, "nothing sent after stop")
  c.eq(box.calls, 1, "onDone once")
  c.eq(s:isRunning(), false)
  c.eq(s.capture:isPending(), false)
  -- Late lines from the aborted request pass through.
  c.eq(m.fed[#m.fed].consumed, false)
  c.eq(s:stop(), false, "nothing to stop")
  -- A new scan can start.
  local again = startScan(s)
  m:run()
  c.eq(again.result.status, "ok")
end)

T.test("stray lines inside blocks during a scan", function(c)
  local resp = responses()
  local lines = {}
  for line in string.gmatch(resp["compare body wearable"] .. "\n", "(.-)\n") do
    lines[#lines + 1] = line
    if string.find(line, "constable badge") then
      lines[#lines + 1] = "Bob tells you 'what are you wearing?'"
    end
  end
  resp["compare body wearable"] = table.concat(lines, "\n")
  resp["compare torso wearable"] = "INFO: a stray line\n" .. resp["compare torso wearable"]
  local m, s = setup(resp)
  local box = startScan(s)
  m:run()
  c.eq(box.result.status, "ok")
  c.eq(#box.result.compares.body.candidates, 8)
  c.eq(#box.result.eqdata.items, 24)
  for _, e in ipairs(m.fed) do
    if e.line == "Bob tells you 'what are you wearing?'" or e.line == "INFO: a stray line" then
      c.eq(e.consumed, false, e.line)
    end
  end
end)

T.test("ignore list skips slots", function(c)
  local m, s = setup()
  local box = startScan(s, { ignore = { "light", "head", "sleeping" } })
  m:run()
  c.eq(box.result.slots[1], "eyes")
  c.eq(box.result.compares.head, nil)
end)
