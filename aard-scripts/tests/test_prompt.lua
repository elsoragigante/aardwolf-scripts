local T = require("testlib")
local prompt = require("aard.prompt")
local util = require("aard.util")

local PLAIN = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "
local BLESSED = "[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] > "

T.test("a prompt without a prefix", function(c)
  c.eq(prompt.has(PLAIN), true)
  c.eq({ prompt.strip(PLAIN) }, { "", true })
  c.eq({ prompt.strip(PLAIN .. "{keyring}") }, { "{keyring}", true })
end)

T.test("a prompt with the [*Daily Blessing*] prefix", function(c)
  c.eq(prompt.has(BLESSED), true)
  c.eq({ prompt.strip(BLESSED) }, { "", true })
  c.eq({ prompt.strip(BLESSED .. "You put Academy Refresh Potion into Vladia's Shopping Bag.") },
    { "You put Academy Refresh Potion into Vladia's Shopping Bag.", true })
  c.eq({ prompt.strip(BLESSED .. "{invdata 3887193971}") }, { "{invdata 3887193971}", true })
  -- Without the trailing space, as Mudlet may deliver it.
  c.eq(prompt.has("[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] >"), true)
end)

T.test("two bonus indicators; and things that are not prompts", function(c)
  c.eq(prompt.has("[*Daily Blessing*] [*Double Exp*] " .. PLAIN), true)
  c.eq(prompt.has("[*Daily Blessing*] "), false)
  c.eq(prompt.has("You see [833/833hp ...] > here"), false)
  c.eq(prompt.has("{invmon}6,3887164451,3887193971,-1"), false)
  c.eq(prompt.has("[Daily Blessing] " .. PLAIN), false, "the prefix needs the stars")
  c.eq(prompt.has(nil), false)
end)

T.test("every prompt line of both new fixtures is recognized", function(c)
  local n = 0
  for _, name in ipairs({ "invmon_01_put_get_keep_wear.txt", "container_01_keep_survives_put_get.txt" }) do
    for _, l in ipairs(util.toLines(T.fixture(name))) do
      if string.find(l, "hp ", 1, true) and string.find(l, "tnl]", 1, true) then
        c.truthy(prompt.has(l), "prompt: " .. l)
        n = n + 1
      end
    end
  end
  c.eq(n, 13)
end)

T.test("a custom pattern is applied after the prefix", function(c)
  c.eq(prompt.has("[*Daily Blessing*] <100hp> ", "^<%d+hp>"), true)
  c.eq(prompt.has(PLAIN, "^<%d+hp>"), false)
end)
