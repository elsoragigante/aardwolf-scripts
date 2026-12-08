-- aard-inveq's inveq.screen tests, run against aard.screen (Session B: one
-- screen module decides for the model's reads and eqcheck's). Same cases;
-- the one deliberate difference: a capture tag on the prompt's line while
-- our own read runs deletes the whole line (aard-scripts 0.1.1, "no bare
-- prompts left over"), where aard-inveq cut only the tag.
local T = require("testlib")
local screen = require("aard.screen")
local mock = require("eqmock")

local PROMPT = mock.PROMPT

-- aard.screen returns { action, texts }; inveq.screen returned action, text.
local function d(line, opts)
  local r = screen.decide(line, opts)
  if r.action == "strip" then return { "strip", r.texts[1] } end
  return { r.action }
end
screen.isTag = screen.isBlockTag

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
  c.eq(d(PROMPT .. "{eqdata}", { consumed = true, hide = false, busy = false }), { "strip", "{eqdata}" })
  c.eq(d(PROMPT .. "{invdetails}", { consumed = true, busy = false }), { "strip", "{invdetails}" })
  -- Changed in aard-scripts 0.1.1: while our own read runs the line goes.
  c.eq(d(PROMPT .. "{eqdata}", { consumed = true, hide = false, busy = true }), { "delete" })
  c.eq(d(PROMPT .. "{invdetails}", { consumed = true, busy = true }), { "delete" })
  -- not captured (no request pending): left alone
  c.eq(d(PROMPT .. "{eqdata}", { consumed = false, busy = false }), { "keep" })
end)

T.test("a prompt followed by other text is never deleted or edited (except our own reply's header)", function(c)
  c.eq(d(PROMPT .. "You have nothing worn on your dual wielded.",
    { consumed = true, hide = false, busy = true }), { "keep" })
  -- Changed in aard-scripts 0.2.0 (seen in Mudlet): our own reply's header
  -- on the prompt's line goes while our read runs, like a block tag.
  c.eq(d(PROMPT .. "Comparing worn 'x' to worn/inventory items:",
    { consumed = true, busy = true }), { "delete" })
  c.eq(d(PROMPT .. "Num Keyword       Description                     Wear Flag",
    { consumed = true, busy = true }), { "delete" })
  -- Not captured, or not busy: kept.
  c.eq(d(PROMPT .. "Comparing worn 'x' to worn/inventory items:", { consumed = false, busy = true }), { "keep" })
  c.eq(d(PROMPT .. "Num Keyword       Description                     Wear Flag", { consumed = true, busy = false }), { "keep" })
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
