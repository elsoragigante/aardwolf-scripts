local T = require("testlib")
local model = require("aard.model")
local world = require("world")
local seed = require("seed")

local POTION, BAG = seed.POTION, seed.BAG

local function verify(w)
  local rep
  w.engine:verify(function(r) rep = r end)
  w:run()
  return rep
end

local function withInvdata(w, fn)
  w.responses["invdata"] = fn(seed.responses()["invdata"])
end

T.test("no drift: one invdata, nothing written", function(c)
  local w = seed.world()
  local r = verify(w)
  c.eq({ r.status, r.ok, #r.added, #r.removed, #r.changed, r.rescanned }, { "ok", true, 0, 0, 0, nil })
  c.eq(w.sent, { "invdata" })
  c.eq(w.drift, {})
  c.eq(w.engine.drifts, 0)
end)

T.test("added, removed and K lost: reported, applied, drift.log written with the last events", function(c)
  local w = seed.world()
  local m = w.engine.model
  -- An event so the log has something to show.
  w:line("{invmon}6,3887164451,3887193971,-1")
  w:line("{invmon}5,3887164451,3887193971,-1")
  -- The bag lost K? No: the reset token loses N; a new item appears; the canoe is gone.
  withInvdata(w, function(s)
    s = string.gsub(s, "3997374231,N,", "3997374231,,", 1)
    s = string.gsub(s, "3889210617,[^\n]*\n", "", 1)
    s = string.gsub(s, "{/invdata}", "4002503299,,a strange new thing,1,10,0,-1,-1\n{/invdata}", 1)
    return s
  end)
  local r = verify(w)
  c.eq({ r.status, r.ok, #r.added, #r.removed, #r.changed }, { "ok", false, 1, 1, 1 })
  c.eq(r.added[1].id, 4002503299)
  c.eq(r.removed[1].id, 3889210617)
  c.eq({ r.changed[1].id, r.changed[1].fields }, { 3997374231, { "flags" } })
  -- Applied.
  c.eq(m:get(3889210617), nil)
  c.eq(m:get(4002503299).name, "a strange new thing")
  c.eq(m:get(3997374231).flagString, "")
  c.eq(w.engine.drifts, 1)
  c.eq(#w.drift, 1)
  local log = w.drift[1]
  c.truthy(string.find(log, "verify: 1 added, 1 removed, 1 changed", 1, true), "header")
  c.truthy(string.find(log, "+ 4002503299 a strange new thing", 1, true), "added line")
  c.truthy(string.find(log, "~ 3997374231", 1, true), "changed line")
  c.truthy(string.find(log, "last 2 events:", 1, true), "the events")
  c.truthy(string.find(log, "{invmon}6,3887164451,3887193971,-1", 1, true), "raw tag text")
  -- Verified: the next verify is clean.
  r = verify(w)
  c.eq(r.ok, true)
end)

T.test("a kept item losing K without an event is drift (the K-lost case)", function(c)
  local w = seed.world()
  w:line("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1")
  local r = verify(w)   -- the game's invdata still says H
  c.eq(r.ok, false)
  c.eq({ r.changed[1].id, r.changed[1].fields }, { POTION, { "flags" } })
  c.eq(w.engine.model:get(POTION).flagString, "H", "fresh data wins")
end)

T.test("an item in the model's bag but at the top level in invdata: location drift", function(c)
  local w = seed.world()
  w.engine.model:move(POTION, { containerId = BAG })   -- as if a get event had been missed
  local r = verify(w)
  c.eq({ r.ok, r.changed[1].fields }, { false, { "location" } })
  c.eq(model.location(w.engine.model:get(POTION)), "carried")
end)

T.test("events during the verify read explain their differences", function(c)
  local w = seed.world()
  local resp = seed.responses()
  w.responses["invdata"] = function()
    -- The potion goes into the bag after the game produced this invdata.
    w:line("{invmon}6,3887164451,3887193971,-1")
    return resp["invdata"]
  end
  local r = verify(w)
  c.eq(r.ok, true)
  c.eq(#r.changed, 1)
  c.eq(r.changed[1].expected, true)
  c.eq(model.location(w.engine.model:get(POTION)), "bag", "the event is replayed after the read")
  c.eq(w.drift, {})
end)

T.test("verify on an empty model seeds it (no drift report)", function(c)
  local w = seed.world{ seed = false }
  local r = verify(w)
  c.eq({ r.status, r.ok, r.rescanned }, { "ok", true, true })
  c.eq(#w.sent, 5)
  c.eq(w.engine.model:counts().carried, 15)
end)

T.test("verify failing (timeout) leaves the model and reports failed; busy is refused", function(c)
  local w = seed.world()
  w.responses["invdata"] = nil
  local g = w.engine.model.generation
  local r = verify(w)
  c.eq({ r.status, r.ok }, { "failed", false })
  c.eq(w.engine.model.generation, g)
  w.responses = seed.responses()
  w.engine:verify(function() end)
  local r2
  w.engine:verify(function(x) r2 = x end)
  c.eq(r2.status, "busy")
  w:run()
end)

T.test("drift.log on disk: appended, rotated", function(c)
  local driftlog = require("aard.driftlog")
  local dir = T.root .. "/build/test-drift"
  os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')
  local path = dir .. "/drift.log"
  c.eq(driftlog.append(path, "one", 10000), true)
  c.eq(driftlog.append(path, "two", 10000), true)
  local f = io.open(path)
  c.eq(f:read("*a"), "one\ntwo\n")
  f:close()
  driftlog.append(path, string.rep("x", 10001), 10000)
  driftlog.append(path, "three", 10000)
  f = io.open(path)
  c.eq(f:read("*a"), "three\n")
  f:close()
  c.truthy(io.open(path .. ".1"), "rotated")
end)
