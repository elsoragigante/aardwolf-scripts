local T = require("testlib")
local colors = require("inveq.colors")

T.test("strips single-letter codes", function(c)
  c.eq(colors.strip("@WA @wH@We@wa@Wv@we@Wn@wl@Wy @wF@Wl@wa@Wm@we"), "A Heavenly Flame")
end)

T.test("strips xterm codes of 2 and 3 digits, with leading zero", function(c)
  c.eq(colors.strip("@x48Neophyte's @x226Insight Crystals@w"), "Neophyte's Insight Crystals")
  c.eq(colors.strip("@x040K@x128o@x040b@x128a@x040lo@x128s@w gauntlets@w"), "Kobalos gauntlets")
end)

T.test("@@ is a literal @", function(c)
  c.eq(colors.strip("mail@@home @Rred@w"), "mail@home red")
  c.eq(colors.strip("@@W"), "@W")
end)

T.test("keeps non-code punctuation", function(c)
  c.eq(colors.strip("a @yra@ggg@yed@w black suit @Y>-|o@w"), "a ragged black suit >-|o")
  c.eq(colors.strip("trailing @"), "trailing @")
end)
