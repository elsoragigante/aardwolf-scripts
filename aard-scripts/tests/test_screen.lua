local T = require("testlib")
local screen = require("aard.screen")
local invmon = require("aard.invmon")

local P = "[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] > "

local function tagsOf(line)
  local t = {}
  for _, ev in ipairs(invmon.parse(line)) do
    if ev.kind ~= "malformed" then t[#t + 1] = ev.text end
  end
  return t
end

local function decide(line, opts)
  local o = {}
  for k, v in pairs(opts or {}) do o[k] = v end
  o.tags = o.tags or tagsOf(line)
  return screen.decide(line, o)
end

T.test("a tag line alone is deleted", function(c)
  c.eq(decide("{invmon}6,3887164451,3887193971,-1").action, "delete")
  c.eq(decide("{invitem}3887164451,KH,Academy Refresh Potion,1,8,0,-1,-1").action, "delete")
  c.eq(decide("{invmon}2,4000542723,-1,23  ").action, "delete", "trailing spaces only")
end)

T.test("a tag sharing its line with other text is cut out; the text stays", function(c)
  local d = decide(P .. "{invmon}6,3887164451,3887193971,-1")
  c.eq(d, { action = "strip", texts = { "{invmon}6,3887164451,3887193971,-1" } })
  d = decide("You put a potion into a bag.{invmon}6,1,2,-1")
  c.eq(d, { action = "strip", texts = { "{invmon}6,1,2,-1" } })
  d = decide("{invmon}6,1,2,-1 and a tell from Bob")
  c.eq(d.action, "strip")
end)

T.test("NEVER delete a line that carries other text", function(c)
  local lines = {
    "You put Academy Refresh Potion into Vladia's Shopping Bag.",
    P .. "You put Academy Refresh Potion into Vladia's Shopping Bag.",
    "Bob tells you '{invmon}6,1,2,-1'",
    "{invmon}garbage",
    "{invmon}6,1,2",
    "{invitem}not a row",
    "Global Quest: Tiana has completed Global Quest # 6758.",
    P .. "{invdata}",
    "You will now see inventory update tags. Really.",
  }
  for _, l in ipairs(lines) do
    for _, opts in ipairs({ {}, { consumed = true, hide = false }, { busy = true }, { ownReply = true } }) do
      local d = decide(l, opts)
      c.truthy(d.action ~= "delete", "kept: " .. l)
    end
  end
  -- Malformed tags are never cut either: the user sees them.
  c.eq(decide("{invmon}garbage").action, "keep")
end)

T.test("captured rows; a block tag on the prompt line; bare prompts while busy", function(c)
  c.eq(decide("3887164451,KH,@CAcademy Refresh Potion@w,1,8,0,-1,-1", { consumed = true, hide = true }).action, "delete")
  c.eq(decide(P .. "{invdata 3887193971}", { consumed = true, hide = false }),
    { action = "strip", texts = { "{invdata 3887193971}" } })
  c.eq(decide(P .. "{invdata 3887193971}", { consumed = true, hide = false, busy = true }).action, "delete",
    "during our own read the prompt carrying our tag goes too (seen in Mudlet)")
  c.eq(decide(P, { busy = true }).action, "delete")
  c.eq(decide(P, { busy = false }).action, "keep")
  c.eq(decide("You will now see inventory update tags.", { ownReply = true }).action, "delete")
  c.eq(decide(P .. "You will now see inventory update tags.", { ownReply = true }).action, "keep")
  c.eq(decide("{invmon}6,1,2,-1", { debug = true }).action, "keep")
end)
