-- The internal API (aard.api) and engine-level behaviour.
local T = require("testlib")
local apimod = require("aard.api")
local seed = require("seed")

local POTION, BAG, SHIELD = seed.POTION, seed.BAG, seed.SHIELD

T.test("ensure seeds an empty model once; concurrent callers share the scan; never synchronous", function(c)
  local w = seed.world{ seed = false }
  local api = apimod.new(w.engine)
  local calls = {}
  api.ensure(function(ok) calls[#calls + 1] = { "a", ok } end)
  api.ensure(function(ok) calls[#calls + 1] = { "b", ok } end)
  c.eq(calls, {}, "not synchronous")
  w:run()
  c.eq(calls, { { "a", true }, { "b", true } })
  c.eq(#w.sent, 5, "one scan")
  -- Fresh: no reads, called back on the next tick.
  w.sent = {}
  api.ensure(function(ok) calls[#calls + 1] = { "c", ok } end)
  c.eq(#calls, 2)
  w:run()
  c.eq(calls[3], { "c", true })
  c.eq(w.sent, {})
end)

T.test("ensure on a failing scan: cb(false, why) exactly once; stop ends waiters", function(c)
  local w = seed.world{ seed = false }
  w.responses["eqdata"] = nil
  local api = apimod.new(w.engine)
  local n, res = 0, nil
  api.ensure(function(ok, err) n = n + 1; res = { ok, err } end)
  w:run()
  c.eq(n, 1)
  c.eq(res[1], false)
  c.truthy(string.find(res[2], "eqdata: timeout", 1, true))
  -- Stop.
  w.responses = seed.responses()
  local r2
  api.ensure(function(ok, err) r2 = { ok, err } end)
  w:advance(0.05)
  w.engine:stop()
  w:run()
  c.eq(r2, { false, "stopped" })
end)

T.test("ensure rescans an uncertain model", function(c)
  local w = seed.world()
  w:line("{invmon}99,1,-1,-1")
  local ok
  apimod.new(w.engine).ensure(function(x) ok = x end)
  w:run()
  c.eq(ok, true)
  c.eq(#w.sent, 5)
  c.eq(w.engine.model.uncertain, false)
end)

T.test("views are copies; item, location, contents, counts", function(c)
  local w = seed.world()
  local api = apimod.new(w.engine)
  local carried = api.carried()
  c.eq(#carried, 15)
  carried[1].name = "changed"
  carried[1].flags.K = true
  c.eq(w.engine.model:get(carried[1].id).name ~= "changed", true)
  c.eq(api.item(POTION).flags.K, nil)
  c.eq(api.location(BAG), "carried")
  c.eq(#api.contents(BAG), 6)
  c.eq(#api.worn(), 1)
  c.eq(#api.keyring(), 1)
  c.eq(api.counts().total, 23)
  c.eq(api.version, 1)
  c.eq(api.item(12345), nil)
end)

T.test("onChange: change type and ids; handler errors never reach the caller; unsubscribe", function(c)
  local w = seed.world()
  local api = apimod.new(w.engine)
  local seen = {}
  local off = api.onChange(function(kind, ids, info) seen[#seen + 1] = { kind, ids[1], info.gear } end)
  api.onChange(function() error("a bad handler") end)
  w:line("{invmon}6,3887164451,3887193971,-1")
  w:line("{invmon}1,4000542723,-1,23")
  off()
  w:line("{invmon}2,4000542723,-1,23")
  c.eq(seen, { { "move", POTION, false }, { "unwear", SHIELD, true } })
end)

T.test("generation vs gearGeneration through events and GMCP level", function(c)
  local w = seed.world()
  local api = apimod.new(w.engine)
  local g, gg = api.generation(), api.gearGeneration()
  w:line("{invmon}6,3887164451,3887193971,-1")          -- potion into the bag
  w:line("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1")
  c.eq({ api.generation(), api.gearGeneration() }, { g + 2, gg })
  w:line("{invmon}1,4000542723,-1,23")                  -- shield removed
  c.eq({ api.generation(), api.gearGeneration() }, { g + 3, gg + 1 })
  w.engine:setCharLevel(28)
  c.eq({ api.charLevel(), api.gearGeneration() }, { 28, gg + 2 })
  w.engine:setCharLevel(28)
  c.eq(api.gearGeneration(), gg + 2)
  w.engine:setCharLevel(29)
  c.eq(api.gearGeneration(), gg + 3)
end)

T.test("API errors never throw; verify callback exactly once", function(c)
  local w = seed.world()
  local api = apimod.new(w.engine)
  w.engine.model.carried = function() error("broken") end
  local v, err = api.carried()
  c.eq(v, nil)
  c.truthy(string.find(err, "broken", 1, true))
  local n = 0
  api.verify(function() n = n + 1 end)
  api.verify(function(r) n = n + 1; c.eq(r.status, "busy") end)
  w:run()
  c.eq(n, 2)
  -- A throwing callback does not break the engine.
  api.verify(function() error("caller bug") end)
  w:run()
  c.eq(w.engine.job, nil)
end)

T.test("status fields", function(c)
  local w = seed.world()
  w:line("{invmon}6,3887164451,3887193971,-1")
  local st = w.engine:status()
  c.eq({ st.seeded, st.eventsApplied, st.drifts, st.uncertain, st.stale, st.invmon, st.counts.inBags },
    { true, 1, 0, false, false, "unknown", 7 })
  local text = require("aard.text").status(st, "0.1.0")
  c.truthy(string.find(table.concat(text, "\n"), "events applied: 1; drifts seen: 0", 1, true))
end)
