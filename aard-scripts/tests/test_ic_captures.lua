-- The first real captures with invmon on (0.3.0 in Mudlet, 2026-12-08):
-- fixtures/invmon_03_unverified_drop_sell_eat_quaff.txt (the package's own
-- unverified-events.log: real game lines with its markup) and
-- fixtures/invclean_01_dispose_with_invmon_actions_log.txt (actions.log of
-- the first invclean dispose). The game lines are replayed into the
-- executor and the model exactly as received.
local T = require("testlib")
local util = require("aard.util")
local invmon = require("aard.invmon")
local modelmod = require("aard.model")
local itemdata = require("aard.itemdata")
local messages = require("aard.ic_messages")
local execute = require("aard.ic_execute")
local mock = require("ic_mock")

local PROMPT = "[1003/1003hp 715/715mn 1065/1065mv 0qt 873tnl] > "

-- The samples of the unverified-events log: { code, before, line, after },
-- game lines only (the package's "===" headers and indentation removed).
local function samples()
  local out, cur = {}, nil
  for _, l in ipairs(util.toLines(T.fixture("invmon_03_unverified_drop_sell_eat_quaff.txt"))) do
    local code = string.match(l, "^=== .- {invmon} action (%d+) ")
    if code then
      cur = { code = tonumber(code), before = {}, after = {} }
      out[#out + 1] = cur
    elseif cur and string.sub(l, 1, 4) == ">>> " then
      cur.line = string.sub(l, 5)
    elseif cur and string.sub(l, 1, 4) == "    " then
      local list = cur.line and cur.after or cur.before
      list[#list + 1] = string.sub(l, 5)
    end
  end
  return out
end

-- The RECV lines of the actions.log fixture, per command sent before them.
local function received()
  local out, cmd = {}, nil
  for _, l in ipairs(util.toLines(T.fixture("invclean_01_dispose_with_invmon_actions_log.txt"))) do
    local sent = string.match(l, "^%[[^%]]+%] SEND (.+)$")
    local recv = string.match(l, "^%[[^%]]+%] RECV ?(.*)$")
    if sent then cmd = sent; out[cmd] = out[cmd] or {}
    elseif recv and cmd then out[cmd][#out[cmd] + 1] = recv end
  end
  return out
end

T.test("invmon_03: four samples; actions 3 and 7 with the ids of a bow (twice), food and a potion", function(c)
  local s = samples()
  c.eq(#s, 4)
  local seen = {}
  for _, x in ipairs(s) do
    local evs = invmon.parse(x.line)
    c.eq(#evs, 1, x.line)
    c.eq(evs[1].kind, "invmon")
    c.eq(evs[1].action, x.code)
    seen[#seen + 1] = string.format("%d:%.0f", evs[1].action, evs[1].id)
    c.eq({ evs[1].containerId, evs[1].wearloc }, { -1, -1 })
  end
  c.eq(seen, { "3:4002745230", "3:4002746055", "7:3935674519", "7:3887164450" })
end)

T.test("invmon_03: the tag order: drop BEFORE its message (on the prompt's line), sell AFTER", function(c)
  local s = samples()
  -- drop: the tag shares the prompt's line, the message follows
  c.truthy(string.find(s[1].line, "^%[%d+/%d+hp .-%] > {invmon}3,"), s[1].line)
  c.eq(s[1].after[1], "You drop an Aylorian Bow.")
  c.eq(s[1].before[1], "{/invdata}", "right after invclean's verify read")
  -- sell: the message, then the tag on its own line
  c.eq(s[2].before[2], "You sell an Aylorian Bow to Master Weaponsmith Xena for 4 gold.")
  c.eq(s[2].line, "{invmon}3,4002746055,-1,-1")
  -- consumed: after the messages
  c.eq(s[3].before, { "You eat Master of Riddles.", "You are now full." })
  c.eq(s[4].before, { "You are already fully healed.", "You are already fully healed." })
end)

T.test("invclean_01: 1 gold coin (singular) is a rewarded sacrifice of the item", function(c)
  local r = received()
  local line
  for _, l in ipairs(r["sacrifice 4002745230"]) do
    if string.find(l, "gives you", 1, true) then line = l end
  end
  local m = messages.parse(line)
  c.eq({ m.kind, m.god, m.gold, m.name }, { "sacrificed", "The Foundation", 1, "an Aylorian Bow" })
  c.eq(messages.unrelated(line, { name = "an Aylorian Bow" }), nil, "the item's own reply")
end)

-- The executor on the real reply lines of a step (in the order received).
local function runStep(kind, item, replies)
  local m = mock.new{ responses = replies }
  local logs = {}
  local ex = execute.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
    config = { actionDelayMs = 300, actionTimeout = 3, promptPattern = "^%[%d+/%d+hp .-%] >" },
    onLog = function(k, t) logs[#logs + 1] = k .. " " .. tostring(t) end }
  m.target = ex
  local result
  ex:run({ { kind = kind, target = { id = item.id, name = item.name } } },
    function() return { item = item } end, function(r) result = r end)
  m:run()
  return result, m.sent, logs
end

T.test("invclean_01 replayed: verify, drop, sacrifice at once, disposed for 1 gold; the tag is no anomaly", function(c)
  local r = received()
  c.eq(r["invdata"] and #r["invdata"] or 0, 0, "the verify read's lines are the engine's (not logged as RECV)")
  local bow = { id = 4002745230, name = "an Aylorian Bow", level = 1, type = 5 }
  local result, sent = runStep("dispose", bow, {
    ["drop 4002745230"] = table.concat(r["drop 4002745230"], "\n"),
    ["sacrifice 4002745230"] = table.concat(r["sacrifice 4002745230"], "\n"),
  })
  c.eq(sent, { "drop 4002745230", "sacrifice 4002745230" })
  c.eq(result.status, "ok")
  c.eq({ result.records[1].status, result.records[1].gold }, { "disposed", 1 })
  c.eq(execute.summary(result)[1], "Dropped and sacrificed (1 gold):")
end)

T.test("invmon_03 replayed: a sale whose tag follows the message is sold, no anomaly", function(c)
  local s = samples()[2]
  local bow = { id = 4002746055, name = "an Aylorian Bow", level = 1, type = 5 }
  -- the reply as received: the message, the tag, a blank line, the prompt
  local reply = table.concat({ s.before[2], s.line, s.after[1], s.after[2] }, "\n")
  local result = runStep("sell", bow, { ["sell 4002746055"] = reply })
  c.eq(result.status, "ok")
  c.eq({ result.records[1].status, result.records[1].gold, result.records[1].keeper },
    { "sold", 4, "Master Weaponsmith Xena" })
end)

T.test("invmon_03 replayed into the model: 3 removes the bow, 7 removes the food and the potion", function(c)
  local m = modelmod.new{ clock = function() return 1000 end }
  local rows = {}
  for _, l in ipairs({ "4002745230,,an Aylorian Bow,1,5,0,-1,-1", "4002746055,,an Aylorian Bow,1,5,0,-1,-1",
    "3935674519,,Master of Riddles,1,14,0,-1,-1", "3887164450,H,@YAcademy Healing Potion@w,1,8,0,-1,-1" }) do
    rows[#rows + 1] = itemdata.parseLine(l)
  end
  m:replace{ inventory = rows }
  local p = invmon.new{ model = m, clock = function() return 1000 end, timer = function() end, config = {} }
  for _, x in ipairs(samples()) do
    for _, ev in ipairs(invmon.parse(x.line)) do p:apply(ev) end
  end
  c.eq(m:counts().total, 0, "all four gone")
  c.eq(m.uncertain, false)
  local _ = PROMPT
end)
