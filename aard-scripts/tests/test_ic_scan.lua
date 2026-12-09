-- Ported from aard-invclean 0.5.0 (tests/test_scan.lua), Session C.
-- invclean has no inventory scan of its own any more: carried items, keys
-- and bag contents come from aard's model. Setup change: the same replies
-- (whole fixture files, noise included) answer the engine's seeding scan
-- through the package (tests/icglue.lua), and the old scan result is
-- aard.ic:view(). Changed expectations are marked "Session C".
local T = require("testlib")
local IG = require("icglue")

local PROMPT = IG.PROMPT

local function responses()
  return {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
end

local function fresh(name, r, opts)
  opts = opts or {}
  r = r or responses()
  local fm = IG.fresh("scan-" .. name, { respond = function(cmd) return r[cmd] end, invmon = "silent",
    latency = opts.latency })
  fm.r = r
  return fm
end

local function scan(fm)
  fm:input("invclean")
  fm:run()
  return fm.env.aard.ic.lastScan
end

T.test("scan: invdata, keyring data, then each container, in order", function(c)
  local fm = fresh("order")
  local result = scan(fm)
  -- Session C: the engine's seeding scan also reads eqdata (worn items)
  c.eq(fm.sent, { "invdata", "eqdata", "keyring data", "invdata 3887193971" })
  c.eq(result.status, "ok")
  c.eq(#result.inventory, 12)
  c.eq(#result.keys, 6)
  c.eq(#result.containers, 1)
  c.eq(result.containers[1].item.id, 3887193971)
  c.eq(result.containers[1].status, "ok")
  c.eq(#result.containers[1].items, 6)
  c.eq(result.errors, {})
  c.eq(fm.env.aard.ic.modelWait, nil)
  -- a second command is refused while one runs
  local fm2 = fresh("order2")
  fm2:input("invclean")
  fm2:input("invclean")
  c.truthy(IG.has(fm2, "a scan is already running"))
end)

T.test("scan: sends are paced and never overlap", function(c)
  local fm = fresh("paced", nil, { latency = 0.05 })
  local times = {}
  local send = fm.env.send
  fm.env.send = function(cmd, echo) times[#times + 1] = fm.now; return send(cmd, echo) end
  scan(fm)
  c.eq(#times, 4, "Session C: eqdata too")
  for i = 2, #times do c.truthy(times[i] - times[i - 1] >= 0.25 - 1e-9, "paced " .. i) end
end)

T.test("scan: keyring timeout is an error, containers still read", function(c)
  -- Session C: changed. The seeding scan is all or nothing: a keyring
  -- timeout fails it, nothing is planned from a half-read model.
  local r = responses()
  r["keyring data"] = nil
  local fm = fresh("keyring", r)
  scan(fm)
  c.truthy(IG.has(fm, "scan failed: failed: keyring data: timeout"), IG.out(fm))
  c.eq(fm.env.aard.ic.lastScan, nil)
  c.eq(fm.env.aard.engine.model:isSeeded(), false)
end)

T.test("scan: invdata timeout fails the scan", function(c)
  local fm = fresh("invdata", {})
  scan(fm)
  c.truthy(IG.has(fm, "scan failed: failed: invdata: timeout"), IG.out(fm))
  c.eq(fm.sent, { "invdata" })
end)

T.test("scan: container timeout recorded per container", function(c)
  -- Session C: changed, as the keyring above.
  local r = responses()
  r["invdata 3887193971"] = nil
  local fm = fresh("bag", r)
  scan(fm)
  c.truthy(IG.has(fm, "scan failed: failed: invdata 3887193971: timeout"), IG.out(fm))
end)

T.test("scan: stop mid-way sends nothing more", function(c)
  local fm = fresh("stop")
  fm:input("invclean")
  -- deliver the invdata reply only, then stop before the next read is sent
  while #fm.sent < 1 or fm.env.aard.engine.scanner.capture:isPending() do fm:run(fm.now + 0.05) end
  c.eq(fm.sent, { "invdata" })
  fm:input("invclean stop")
  fm:run()
  c.truthy(IG.has(fm, "[invclean] stopped"), IG.out(fm))
  c.eq(fm.sent, { "invdata" })
  fm:input("invclean stop")
  c.truthy(IG.has(fm, "nothing to stop"))
end)

T.test("scan: a large container id is sent in full", function(c)
  local fm = fresh("large", {
    ["invdata"] = "{invdata}\n4294967295,,a sack,1,11,0,-1,-1\n{/invdata}",
    ["keyring data"] = "{keyring}\n{/keyring}",
    ["invdata 4294967295"] = "{invdata 4294967295}\n{/invdata}",
  })
  local result = scan(fm)
  c.eq(fm.sent[4], "invdata 4294967295", "Session C: after eqdata")
  c.eq(result.keys, {})
  c.eq(result.containers[1].items, {})
end)
