-- Ported from aard-invclean 0.5.0 (tests/test_screen.lua), Session C.
-- Setup change: invclean's screen decisions are made by aard.screen now
-- (one decision for every line, a table { action, texts }). Changed
-- expectation, marked: a block tag on the prompt's line during our own read
-- deletes the whole line (aard-scripts 0.1.1), where aard-invclean cut only
-- the tag and left a bare prompt (the "four leftover prompts" of its plan).
local T = require("testlib")
local screen = require("aard.screen")

local PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

local function d(line, opts) return screen.decide(line, opts).action end

T.test("decide", function(c)
  c.eq(d("3887164449,H,x,1,8,0,-1,-1", { consumed = true, hide = true }), "delete")
  c.eq(d("You say 'hi'", { busy = true }), "keep")
  c.eq(d(PROMPT, { busy = true }), "delete")
  c.eq(d(PROMPT, { busy = false }), "keep")
  -- Session C: changed (the whole line goes while our read runs)
  c.eq(d(PROMPT .. "{keyring}", { consumed = true, busy = true }), "delete")
  c.eq(d(PROMPT .. "{invdata 3887193971}", { consumed = true, busy = true }), "delete")
  -- ... and is cut, as before, when it arrives after our read
  c.eq(screen.decide(PROMPT .. "{keyring}", { consumed = true, busy = false }),
    { action = "strip", texts = { "{keyring}" } })
  c.eq(d(PROMPT .. "Your keyring holds:", { consumed = false, busy = true }), "keep")
  c.eq(d(PROMPT .. "{keyring}", { consumed = false, busy = true }), "keep")
  c.eq(d("x", { consumed = true, hide = true, debug = true }), "keep")
end)

T.test("isTag", function(c)
  c.eq(screen.isBlockTag("{invdata}"), true)
  c.eq(screen.isBlockTag("{/keyring}"), true)
  c.eq(screen.isBlockTag("{invdata 123}"), true)
  c.eq(screen.isBlockTag("{invdata} x"), false)
end)
