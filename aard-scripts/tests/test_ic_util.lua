-- Ported from aard-invclean 0.5.0 (tests/test_util.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.util and invclean.colors.
local T = require("testlib")
local util = require("aard.ic_util")
local colors = require("aard.colors")

local PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "

T.test("colors: letter codes, xterm codes, @@", function(c)
  c.eq(colors.strip("@WDaily Blessing @CCampaign Reset Token@w"), "Daily Blessing Campaign Reset Token")
  c.eq(colors.strip("@x226x|| @x048A MAGIC SCHOOL BUS @x226||x@w"), "x|| A MAGIC SCHOOL BUS ||x")
  c.eq(colors.strip("@C(@w!@C(@GGriffon's Blood@C)@w!@C)@w"), "(!(Griffon's Blood)!)")
  c.eq(colors.strip("@CMa@cst@Cer @wof @GR@gi@Gddl@ge@Gs@w"), "Master of Riddles")
  c.eq(colors.strip("mail@@home"), "mail@home")
  c.eq(colors.strip("50 @ 3"), "50 @ 3")
  c.eq(colors.strip("end@"), "end@")
  c.eq(colors.strip(nil), nil)
end)

T.test("util: splitPlain keeps empty fields", function(c)
  c.eq(util.splitPlain("a||b|", "|"), { "a", "", "b", "" })
  c.eq(util.splitPlain("", ","), { "" })
end)

T.test("util: stripPrompt", function(c)
  c.eq({ util.stripPrompt(PROMPT .. "{keyring}") }, { "{keyring}", true })
  c.eq({ util.stripPrompt(PROMPT .. "     (Glow) x (1)") }, { "     (Glow) x (1)", true })
  c.eq({ util.stripPrompt("{invdata}") }, { "{invdata}", false })
  c.eq({ util.stripPrompt(nil) }, { "", false })
end)

T.test("util: toLines and number", function(c)
  c.eq(util.toLines("a\r\nb\n"), { "a", "b" })
  c.eq(util.toLines({ "x\r" }), { "x" })
  c.eq(util.number("6,550,000"), 6550000)
  c.eq(util.number("x"), nil)
end)
