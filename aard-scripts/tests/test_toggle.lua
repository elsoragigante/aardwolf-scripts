-- The invmon toggle handshake with scripted replies.
local T = require("testlib")
local world = require("world")
local seed = require("seed")

local ON = "You will now see inventory update tags."
local OFF = "You will no longer see inventory update tags."

-- A game whose invmon setting starts in `state` and flips on each `invmon`.
local function game(state, silent)
  local g = { state = state, count = 0 }
  g.respond = function()
    g.count = g.count + 1
    if silent then return nil end
    g.state = g.state == "on" and "off" or "on"
    return (g.state == "on" and ON or OFF) .. "\n\n" .. world.PROMPT
  end
  return g
end

local function make(state, silent, cfg)
  local g = game(state, silent)
  local responses = seed.responses()
  responses["invmon"] = g.respond
  local c2 = { autoInvmon = false }
  for k, v in pairs(cfg or {}) do c2[k] = v end
  local w = world.new{ responses = responses, config = c2 }
  return w, g
end

T.test("on at the first try: one send, the reply is hidden", function(c)
  local w, g = make("off")
  local res
  w.engine:setInvmon("on", function(ok, state) res = { ok, state } end)
  w:run()
  c.eq(res, { true, "on" })
  c.eq(w.sent, { "invmon" })
  c.eq(g.state, "on")
  c.eq(w.screen[1].action, "delete", "our own toggle reply is hidden")
  c.eq(w.screen[3].action, "delete", "the bare prompt after it too")
end)

T.test("'no longer' -> a second send -> on", function(c)
  local w, g = make("on")
  local res
  w.engine:setInvmon("on", function(ok, state) res = { ok, state } end)
  w:run()
  c.eq(res, { true, "on" })
  c.eq(w.sent, { "invmon", "invmon" })
  c.eq(g.state, "on")
end)

T.test("turning it off works the same way", function(c)
  local w, g = make("on")
  local res
  w.engine:setInvmon("off", function(ok, state) res = { ok, state } end)
  w:run()
  c.eq({ res, w.sent, g.state }, { { true, "off" }, { "invmon" }, "off" })
  w, g = make("off")
  w.engine:setInvmon("off", function(ok, state) res = { ok, state } end)
  w:run()
  c.eq({ res, w.sent, g.state }, { { true, "off" }, { "invmon", "invmon" }, "off" })
end)

T.test("no reply -> no-events mode, one clear warning, model stale after modelMaxAgeSec", function(c)
  local w = make("off", true, { modelMaxAgeSec = 600 })
  local res
  w.engine:setInvmon("on", function(ok, state, why) res = { ok, state, why } end)
  w:run()
  c.eq(res, { false, "noevents", "timeout" })
  c.eq(w.sent, { "invmon" })
  c.eq(#w.said, 1)
  c.truthy(string.find(w.said[1], "no-events mode", 1, true))
  -- The model still works, but goes stale.
  w.engine:scan(function() end)
  w:run()
  c.eq((w.engine:isStale()), false)
  w:advance(601)
  c.eq((w.engine:isStale()), true)
  -- A second timeout warns no more.
  w.engine:setInvmon("on", function() end)
  w:run()
  c.eq(#w.said, 1)
end)

T.test("autoInvmon: the handshake starts at the first prompt, not before", function(c)
  local w, g = make("off", false, { autoInvmon = true })
  w:line("Welcome to Aardwolf!")
  w:run()
  c.eq(w.sent, {}, "no prompt yet: nothing sent (it could be the login)")
  w:line(world.PROMPT)
  w:run()
  c.eq(w.sent, { "invmon" })
  c.eq(g.state, "on")
  c.eq(w.engine.toggle.state, "on")
  w:line(world.PROMPT)
  w:run()
  c.eq(#w.sent, 1, "only once")
end)

T.test("autoInvmon is not applied while aard-invclean is installed (silent); invmon on still works", function(c)
  -- Session C: changed expectation. The engine prints nothing (the glue's
  -- coexistence line says the old package is installed), and the obsolete
  -- invmonWithInvclean no longer overrides it.
  local g = game("off")
  local responses = seed.responses()
  responses["invmon"] = g.respond
  local w = world.new{ responses = responses, config = { autoInvmon = true }, others = { invclean = true } }
  w:line(world.PROMPT)
  w:run()
  c.eq(w.sent, {})
  c.eq(#w.said, 0)
  c.eq(w.engine:status().invmonSkipped, "the old aard-invclean is installed")
  w.engine:setInvmon("on", function() end)
  w:run()
  c.eq(g.state, "on")
  -- The obsolete setting is read without error and ignored.
  responses["invmon"] = game("off").respond
  local w2 = world.new{ responses = responses, config = { autoInvmon = true, invmonWithInvclean = true },
    others = { invclean = true } }
  w2:line(world.PROMPT)
  w2:run()
  c.eq(w2.sent, {})
end)

T.test("a toggle the user types is noticed and stays on screen; turning it back on marks the model uncertain", function(c)
  local w = seed.world()
  local d = w:line(ON)
  c.eq({ d.action, w.engine.toggle.state }, { "keep", "on" })
  d = w:line(OFF)
  c.eq({ d.action, w.engine.toggle.state }, { "keep", "off" })
  c.eq(w.engine.model.uncertain, false)
  w:line(ON)
  c.eq(w.engine.model.uncertain, true, "events may have been missed while it was off")
end)

T.test("disconnect: state unknown, re-armed, model uncertain", function(c)
  local w = seed.world{ config = { autoInvmon = true } }
  w.engine:disconnected()
  c.eq({ w.engine.toggle.state, w.engine.autoArmed, w.engine.model.uncertain }, { "unknown", true, true })
end)
