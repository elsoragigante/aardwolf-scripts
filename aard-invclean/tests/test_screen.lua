-- invclean.screen and invclean.config.
local T = require("testlib")
local screen = require("invclean.screen")

local PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

T.test("decide", function(c)
  c.eq(screen.decide("3887164449,H,x,1,8,0,-1,-1", { consumed = true, hide = true }), "delete")
  c.eq(screen.decide("You say 'hi'", { busy = true }), "keep")
  c.eq(screen.decide(PROMPT, { busy = true }), "delete")
  c.eq(screen.decide(PROMPT, { busy = false }), "keep")
  c.eq({ screen.decide(PROMPT .. "{keyring}", { consumed = true, busy = true }) }, { "strip", "{keyring}" })
  c.eq({ screen.decide(PROMPT .. "{invdata 3887193971}", { consumed = true, busy = true }) },
    { "strip", "{invdata 3887193971}" })
  c.eq(screen.decide(PROMPT .. "Your keyring holds:", { consumed = false, busy = true }), "keep")
  c.eq(screen.decide(PROMPT .. "{keyring}", { consumed = false, busy = true }), "keep")
  c.eq(screen.decide("x", { consumed = true, hide = true, debug = true }), "keep")
end)

T.test("isTag", function(c)
  c.eq(screen.isTag("{invdata}"), true)
  c.eq(screen.isTag("{/keyring}"), true)
  c.eq(screen.isTag("{invdata 123}"), true)
  c.eq(screen.isTag("{invdata} x"), false)
end)
