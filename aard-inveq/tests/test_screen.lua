local T = require("testlib")
local screen = require("inveq.screen")
local mock = require("mock")

local PROMPT = mock.PROMPT

local function d(line, opts) return { screen.decide(line, opts) } end

T.test("captured lines without a prompt are deleted, others kept", function(c)
  c.eq(d("{eqdata}", { consumed = true, hide = true }), { "delete" })
  c.eq(d("You say 'hi'", { consumed = false, hide = false, busy = true }), { "keep" })
  c.eq(d("", { consumed = true, hide = false }), { "keep" })
end)

T.test("bare prompts: deleted only while busy", function(c)
  c.eq(d(PROMPT, { busy = true }), { "delete" })
  c.eq(d(PROMPT, { busy = false }), { "keep" })
  c.eq(d("[833/833hp 609/609mn 957/957mv 0qt 954tnl] >", { busy = true }), { "delete" })
end)

T.test("a capture tag after the prompt is stripped, the prompt stays", function(c)
  c.eq(d(PROMPT .. "{eqdata}", { consumed = true, hide = false, busy = true }), { "strip", "{eqdata}" })
  c.eq(d(PROMPT .. "{invdetails}", { consumed = true, busy = true }), { "strip", "{invdetails}" })
  -- not captured (no request pending): left alone
  c.eq(d(PROMPT .. "{eqdata}", { consumed = false, busy = false }), { "keep" })
end)

T.test("a prompt followed by other text is never deleted or edited", function(c)
  c.eq(d(PROMPT .. "You have nothing worn on your dual wielded.",
    { consumed = true, hide = false, busy = true }), { "keep" })
  c.eq(d(PROMPT .. "Comparing worn 'x' to worn/inventory items:",
    { consumed = true, busy = true }), { "keep" })
  c.eq(d(PROMPT .. "{invheader}1|2|Armor", { consumed = true, busy = true }), { "keep" })
  c.eq(d(PROMPT .. "Bob tells you 'hi'", { busy = true }), { "keep" })
end)

T.test("debug: everything is kept", function(c)
  c.eq(d("{eqdata}", { consumed = true, hide = true, debug = true }), { "keep" })
  c.eq(d(PROMPT, { busy = true, debug = true }), { "keep" })
  c.eq(d(PROMPT .. "{eqdata}", { consumed = true, busy = true, debug = true }), { "keep" })
end)

T.test("isTag", function(c)
  c.eq(screen.isTag("{eqdata}"), true)
  c.eq(screen.isTag("{/invdata}"), true)
  c.eq(screen.isTag("{statmod}Hit roll|1"), false)
  c.eq(screen.isTag("{ eqdata }"), false)
end)
