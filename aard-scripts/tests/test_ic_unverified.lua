-- Session C: {invmon} action codes without a real capture yet (3, 7, 9, 10,
-- 11, 12) are written with the two lines before and after them to
-- <profile>/aard-scripts-data/unverified-events.log, at most 5 samples per
-- code per session, so real captures can be pasted back. Never fatal.
-- The tags here are synthetic (their format is invmon_01's).
local T = require("testlib")
local unverified = require("aard.unverified")
local invmon = require("aard.invmon")
local G = require("ic_game")

local function feed(u, lines)
  for _, l in ipairs(lines) do u:line(l, invmon.parse(l)) end
end

T.test("a sample: the raw line, two lines before and two after", function(c)
  local out = {}
  local u = unverified.new{ write = function(s) out[#out + 1] = s end, clock = function() return 0 end }
  feed(u, { "one", "two", "three", "{invmon}3,4100000011,-1,-1", "You sell a ball.", "", "[prompt] > " })
  c.eq(#out, 1)
  c.truthy(string.find(out[1], "{invmon} action 3 (no real capture yet)", 1, true), out[1])
  c.truthy(string.find(out[1], "    two\n    three\n>>> {invmon}3,4100000011,-1,-1\n    You sell a ball.\n    \n", 1, true), out[1])
  c.eq(string.find(out[1], "one", 1, true), nil, "only two before")
end)

T.test("only the unverified codes; at most 5 per code; flush writes an open sample", function(c)
  local out = {}
  local u = unverified.new{ write = function(s) out[#out + 1] = s end }
  -- observed codes (1, 2, 4, 5, 6) are never sampled
  feed(u, { "{invmon}1,1,-1,23", "{invmon}2,1,-1,23", "{invmon}4,2,-1,-1", "{invmon}5,3,4,-1", "{invmon}6,3,4,-1", "a", "b" })
  c.eq(#out, 0)
  for i = 1, 7 do feed(u, { "{invmon}7," .. i .. ",-1,-1", "x", "y" }) end
  c.eq(#out, 5, "five samples of action 7")
  for _, code in ipairs({ 9, 10, 11, 12 }) do feed(u, { "{invmon}" .. code .. ",1,-1,-1", "x", "y" }) end
  c.eq(#out, 9)
  feed(u, { "{invmon}3,9,-1,-1" })
  c.eq(#out, 9, "waits for its after-lines")
  u:flush()
  c.eq(#out, 10)
  -- a failing writer is never fatal
  local bad = unverified.new{ write = function() error("disk full") end }
  feed(bad, { "{invmon}3,1,-1,-1", "a", "b" })
  c.truthy(true, "no error")
end)

T.test("the package writes unverified-events.log while invclean sells (one sample per sale, max 5)", function(c)
  local fm, _, h = G.fresh("unverified")
  G.prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run()
  c.eq(#G.mutating(fm), 4)
  local text = G.readFile(h .. "/aard-scripts-data/unverified-events.log") or ""
  local n = 0
  for _ in string.gmatch(text, "{invmon} action 3 %(no real capture yet%)") do n = n + 1 end
  c.eq(n, 4, text)
  c.truthy(string.find(text, ">>> {invmon}3,4100000011,-1,-1\n    You sell a bright red ball to Master Weaponsmith Xena for 1 gold.\n", 1, true), text)
  -- the sixth and later samples of a code in one session are not written
  for i = 1, 4 do fm:line("{invmon}3,99" .. i .. ",-1,-1"); fm:line("a"); fm:line("b") end
  text = G.readFile(h .. "/aard-scripts-data/unverified-events.log")
  n = 0
  for _ in string.gmatch(text, "action 3 ") do n = n + 1 end
  c.eq(n, 5)
end)
