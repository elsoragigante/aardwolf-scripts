local T = require("testlib")
local scan = require("aard.eq_scan")
local deep = require("aard.eq_deep")
local invdetails = require("aard.eq_invdetails")
local mock = require("eqmock")

local PROMPT = mock.PROMPT
local CONFIG = {
  timeout = 5, sendDelay = 0.25, ignore = { "sleeping" },
  promptPattern = "^%[%d+/%d+hp .-%] >",
  deepTypes = { 1, 3, 4, 5, 6, 7 }, maxEmpty = 3,
}

local function block(id, level, wearloc, flags, score)
  return table.concat({
    "{invdetails}",
    string.format("{invheader}%d|%d|Armor|10|1|%s|%s|||||||%d", id, level, wearloc, flags, score),
    "{/invdetails}",
    PROMPT,
  }, "\n")
end

local function item(id, itype, level, name)
  return { id = id, type = itype, level = level, wearloc = -1, name = name or ("item " .. id) }
end

-- 10-13 fit "above", 14 is a key (type 13, never looked up), 15 never
-- answers, 20-29 are head items (another flag).
local function world()
  local inv = { items = {
    item(10, 7, 20, "a floating orb"),
    item(11, 6, 30, "a high orb"),
    item(12, 7, 5, "a dark orb"),
    item(13, 1, 1, "a small orb"),
    item(14, 13, 1, "a key"),
    item(15, 7, 1, "a silent thing"),
  } }
  local resp = {
    ["invdetails 10"] = block(10, 20, "above", "magic, v3", 40),
    ["invdetails 11"] = block(11, 30, "above", "glow", 90),
    ["invdetails 12"] = block(12, 5, "above", "anti-good, anti-neutral, v3", 60),
    ["invdetails 13"] = block(13, 1, "above", "", 1),
  }
  for id = 20, 29 do
    inv.items[#inv.items + 1] = item(id, 7, 1)
    resp["invdetails " .. id] = block(id, 1, "head", "", 99)
  end
  return inv, resp
end

local UNCHECKED = { { flag = "above", slots = { "above" } } }

local function setup(resp)
  local m = mock.new{ responses = resp }
  local s = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
    clock = m.clock, config = CONFIG }
  m.target = s
  return m, s, deep.new{ scanner = s, config = CONFIG }
end

local function start(d, job)
  local box = { progress = {} }
  job.onProgress = function(done, total) box.progress[#box.progress + 1] = done .. "/" .. total end
  box.ok, box.why = d:run(job, function(r) box.result = r; box.calls = (box.calls or 0) + 1 end)
  return box
end

local function foundIds(r)
  local out = {}
  for i, x in ipairs(r.found[1].items) do out[i] = x.id end
  return out
end

T.test("itemsToCheck keeps carried items of the configured types", function(c)
  local inv = world()
  local list = deep.itemsToCheck(inv, CONFIG.deepTypes)
  c.eq(#list, 15, "all but the key")
  c.eq(#deep.itemsToCheck({ items = { { id = 1, type = 7, wearloc = 12 } } }, { 7 }), 0, "worn")
end)

T.test("no level: nothing filtered, sorted by score, anti-* flags as warnings", function(c)
  local inv, resp = world()
  local m, s, d = setup(resp)
  local box = start(d, { unchecked = UNCHECKED, invdata = inv })
  c.eq(box.ok, true)
  m:run()
  local r = box.result
  c.eq(box.calls, 1)
  c.eq(r.status, "ok")
  c.eq(r.total, 15)
  c.eq(r.done, 15)
  c.eq(r.fetched, 14)
  c.eq(r.level, nil)
  c.eq(foundIds(r), { 11, 12, 10 }, "top 3 of 4 by score")
  c.eq(r.found[1].items[2].warnings, { "anti-good", "anti-neutral" })
  c.eq(r.found[1].items[2].level, 5)
  c.eq(r.found[1].items[1].warnings, {})
  c.eq(r.errors, { "invdetails 15: timeout" })
  c.eq(box.progress, { "10/15" })
  c.eq(m.overlap, 0, "one command at a time")
  for i = 2, #m.sent do
    c.truthy(m.sent[i].at - m.sent[i - 1].at >= 0.25 - 1e-9, "paced: " .. m.sent[i].cmd)
  end
  c.eq(s:isRunning(), false)
end)

T.test("level 25: items above it are dropped; alignment never filters", function(c)
  local inv, resp = world()
  local m, _, d = setup(resp)
  local box = start(d, { unchecked = UNCHECKED, invdata = inv, level = 25 })
  m:run()
  local r = box.result
  c.eq(r.level, 25)
  c.eq(r.tooHigh, 1)
  c.eq(foundIds(r), { 12, 10, 13 })
  c.eq(r.found[1].items[1].warnings, { "anti-good", "anti-neutral" })
end)

T.test("the cache: second run sends nothing new; ids no longer carried are dropped", function(c)
  local inv, resp = world()
  local m, _, d = setup(resp)
  start(d, { unchecked = UNCHECKED, invdata = inv })
  m:run()
  c.eq(d:cacheSize(), 14)
  local n = #m.sent
  local box = start(d, { unchecked = UNCHECKED, invdata = inv })
  m:run()
  c.eq(m:sentCommands()[n + 1], "invdetails 15", "only the item that timed out")
  c.eq(#m.sent, n + 1)
  c.eq(box.result.fromCache, 14)
  c.eq(foundIds(box.result), { 11, 12, 10 })
  -- Item 11 dropped from inventory: its cache entry goes.
  table.remove(inv.items, 2)
  box = start(d, { unchecked = UNCHECKED, invdata = inv })
  m:run()
  c.eq(d:cacheSize(), 13)
  c.eq(foundIds(box.result), { 12, 10, 13 })
end)

T.test("stop aborts the lookups", function(c)
  local inv, resp = world()
  local m, s, d = setup(resp)
  local box = start(d, { unchecked = UNCHECKED, invdata = inv })
  while #m.sent < 3 do m:run(m.now + 0.05) end
  c.eq(s:stop(), true)
  c.eq(box.result.status, "stopped")
  c.eq(box.calls, 1)
  local n = #m.sent
  m:run()
  c.eq(#m.sent, n, "nothing sent after stop")
  c.eq(s:isRunning(), false)
end)

T.test("busy scanner and missing invdata are refused", function(c)
  local inv, resp = world()
  local _, s, d = setup(resp)
  c.eq(select(2, d:run({ unchecked = UNCHECKED }, nil)), "no invdata (run eqcheck first)")
  s:sweep({}, function() end) -- Session B: the eq scanner's job is the compare sweep
  local ok, why = d:run({ unchecked = UNCHECKED, invdata = inv }, nil)
  c.eq(ok, false)
  c.eq(why, "a scan is already running")
end)

T.test("real invdetails fixture: wearloc and flags as deep sees them", function(c)
  local items = invdetails.parse(T.fixture("from-inveq/invdetails.txt"))
  c.eq(items[3].wearloc, "wield")
  c.eq(deep.warningsFor(items[3]), { "anti-good" })
  c.eq(deep.warningsFor(items[1]), {})
end)
