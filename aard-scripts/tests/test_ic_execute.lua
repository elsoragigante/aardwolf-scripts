-- Ported from aard-invclean 0.5.0 (tests/test_execute.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.execute: the action queue with scripted game replies, in virtual
-- time (tests/mock.lua). Reply texts follow fixtures 06/07/08; the by-id
-- replies are ASSUMED to read like the name-based ones (never captured).
local T = require("testlib")
local execute = require("aard.ic_execute")
local actions = require("aard.ic_actions")
local mock = require("ic_mock")
local W = require("ic_actionworld")

local PROMPT = mock.PROMPT
local ID = W.ID
local FIX08 = T.fixture("08_boots_disposal.txt")
local DROP_LINE = string.match(FIX08, "You drop [^\n]+")
local SAC_LINE = string.match(FIX08, "The Foundation is not impressed with [^\n]+")

local function sold(name, gold)
  return "You sell " .. name .. " to Master Weaponsmith Xena for " .. gold .. " gold.\n\n" .. PROMPT
end
local function notInterested(name)
  -- Fixture 07: the reply shares the previous prompt's line.
  return PROMPT .. "Master Weaponsmith Xena is not interested in " .. name .. ".\n\n" .. PROMPT
end

local CONFIG = { actionDelayMs = 300, actionTimeout = 3, promptPattern = "^%[%d+/%d+hp .-%] >" }

-- A runner over the actionworld scan: every step is revalidated against it.
local function setup(responses, opts)
  opts = opts or {}
  local m = mock.new{ responses = responses }
  local logs, unknown = {}, {}
  local ex = execute.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer,
    config = opts.config or CONFIG,
    onLog = function(kind, text) logs[#logs + 1] = kind .. " " .. tostring(text) end,
    onUnknown = function(cmd, lines, why) unknown[#unknown + 1] = { cmd = cmd, lines = lines, why = why } end }
  m.target = ex
  local s, ctx = opts.scan or W.scan(), opts.ctx or W.ctx()
  local times = {}
  local send = m.send
  m.send = function(cmd) times[#times + 1] = { cmd = cmd, at = m.now }; return send(cmd) end
  ex.send = m.send
  local function check(kind, target) return actions.revalidate(kind, target, s, ctx) end
  local function steps(list)
    local out = {}
    for _, st in ipairs(list) do
      out[#out + 1] = { kind = st[1], target = actions.snapshot(W.row(s, ID[st[2]])) }
    end
    return out
  end
  return { m = m, ex = ex, logs = logs, unknown = unknown, times = times, check = check, steps = steps, scan = s }
end

local function statuses(result)
  local out = {}
  for _, r in ipairs(result.records) do out[#out + 1] = r.status end
  return out
end

T.test("all-success batch: sell, sell, dispose, keep; paced; sacrifice right after the drop", function(c)
  local r = W.rules()
  r.gearPolicy = "sell"
  local t = setup({
    ["sell 4100000011"] = sold("a bright red ball", 1),
    ["sell 4100000012"] = PROMPT .. "\n" .. sold("a businesslike skirt", 11),   -- a stray prompt first
    ["drop 4100000015"] = DROP_LINE .. "\n\n" .. PROMPT,
    ["sacrifice 4100000015"] = PROMPT .. SAC_LINE .. "\n" .. PROMPT,
    ["keep 4100000029"] = "Keep status added to a silver ring.\n**NOTE: This is NOT the same as a 'keepflag' which is a trivia point\n        option that makes an item not count towards your item limit.\n\n" .. PROMPT,
  }, { ctx = W.ctx{ rules = r } })
  local result
  t.ex:run(t.steps{ { "sell", "ball" }, { "sell", "skirt" }, { "dispose", "boots" }, { "keep", "ring" } },
    t.check, function(res) result = res end)
  t.m:run()
  c.eq(result.status, "ok")
  c.eq(t.m.sent, { "sell 4100000011", "sell 4100000012", "drop 4100000015", "sacrifice 4100000015", "keep 4100000029" })
  c.eq(statuses(result), { "sold", "sold", "disposed", "kept" })
  c.eq(result.records[2].gold, 11)
  -- Pacing: 300 ms between actions; the sacrifice goes out the moment the drop reply is seen.
  local at = {}
  for _, x in ipairs(t.times) do at[x.cmd] = x.at end
  c.truthy(at["sell 4100000012"] - at["sell 4100000011"] >= 0.3, "paced")
  c.truthy(math.abs(at["sacrifice 4100000015"] - (at["drop 4100000015"] + 0.1)) < 1e-9, "no delay before sacrifice")
  local lines, gold = execute.summary(result)
  c.eq(gold, 12)
  c.eq(lines[1], "Sold 2 items for 12 gold:")
  c.truthy(string.find(table.concat(lines, "\n"), "Dropped and sacrificed:\n  Aylorian Academy training boots (id 4100000015)", 1, true))
  c.eq(#t.unknown, 0)
  c.eq(t.ex:isRunning(), false)
end)

T.test("shop refusal mid-batch is recorded and the batch goes on", function(c)
  local r = W.rules()
  r.gearPolicy = "sell"
  local t = setup({
    ["sell 4100000011"] = notInterested("a bright red ball"),
    ["sell 4100000012"] = sold("a businesslike skirt", 11),
  }, { ctx = W.ctx{ rules = r } })
  local result
  t.ex:run(t.steps{ { "sell", "ball" }, { "sell", "skirt" } }, t.check, function(res) result = res end)
  t.m:run()
  c.eq(result.status, "ok")
  c.eq(statuses(result), { "refused", "sold" })
  c.eq(result.records[1].keeper, "Master Weaponsmith Xena")
  local text = table.concat(execute.summary(result), "\n")
  c.truthy(string.find(text, "Refused by the shop (1; kept as REFUSED, another shop may buy them):\n  a bright red ball (id 4100000011): Master Weaponsmith Xena is not interested", 1, true), text)
end)

T.test("an unrecognized reply stops the queue: nothing further is sent, raw lines kept", function(c)
  local r = W.rules()
  r.gearPolicy = "sell"
  local t = setup({
    ["sell 4100000011"] = "You can't do that here.\n" .. PROMPT,
    ["sell 4100000012"] = sold("a businesslike skirt", 11),
  }, { ctx = W.ctx{ rules = r } })
  local result
  t.ex:run(t.steps{ { "sell", "ball" }, { "sell", "skirt" }, { "sell", "skirt2" } }, t.check,
    function(res) result = res end)
  t.m:run()
  c.eq(result.status, "anomaly")
  c.eq(t.m.sent, { "sell 4100000011" })
  c.eq(result.anomaly.lines, { "You can't do that here." })
  c.eq(#result.notSent, 2)
  c.eq(t.unknown[1].cmd, "sell 4100000011")
  local text = table.concat(execute.summary(result), "\n")
  c.truthy(string.find(text, "Stopped: unrecognized reply after 'sell 4100000011'. Raw reply:\n  | You can't do that here.", 1, true), text)
  c.truthy(string.find(text, "Not sent (2):\n  a businesslike skirt (id 4100000012)\n  a businesslike skirt (id 4100000013)", 1, true), text)
  -- The reply for another item, a wrong count, or extra noise: all stop too.
  for _, reply in ipairs({ sold("a dull dagger", 5), "You sell 2 * a bright red ball to X for 2 gold.\n" .. PROMPT,
    "You sell a bright red ball to X for 1 gold.\nMarket: Bid of 6,550,000 gold on a card\n" .. PROMPT }) do
    local t2 = setup({ ["sell 4100000011"] = reply, ["sell 4100000012"] = sold("a businesslike skirt", 11) },
      { ctx = W.ctx{ rules = r } })
    local res2
    t2.ex:run(t2.steps{ { "sell", "ball" }, { "sell", "skirt" } }, t2.check, function(x) res2 = x end)
    t2.m:run()
    c.eq({ res2.status, #t2.m.sent }, { "anomaly", 1 }, reply)
  end
end)

T.test("no reply within 3 s stops the queue", function(c)
  local t = setup({ ["sell 4100000011"] = "You sell a bright red ball to Xena for 1 gold." })  -- no prompt
  local result, endAt
  t.ex:run(t.steps{ { "sell", "ball" }, { "dispose", "boots" } }, t.check,
    function(res) result = res; endAt = t.m.now end)
  t.m:run()
  c.eq(result.status, "timeout")
  c.eq(t.m.sent, { "sell 4100000011" })
  c.truthy(math.abs(endAt - 3) < 1e-9, "after 3 s: " .. tostring(endAt))
  c.eq(result.records[1].status, "unconfirmed")
  c.truthy(string.find(table.concat(execute.summary(result), "\n"), "no reply within 3 s", 1, true))
end)

T.test("stop aborts: nothing more is sent, the in-flight command is unconfirmed", function(c)
  local t = setup({ ["sell 4100000011"] = sold("a bright red ball", 1), ["drop 4100000015"] = DROP_LINE .. "\n" .. PROMPT })
  local result
  t.ex:run(t.steps{ { "sell", "ball" }, { "dispose", "boots" } }, t.check, function(res) result = res end)
  -- Stop between the two actions (during the 300 ms pause).
  t.m.timer(0.2, function() t.ex:stop() end)
  t.m:run()
  c.eq(result.status, "stopped")
  c.eq(t.m.sent, { "sell 4100000011" })
  c.eq(statuses(result), { "sold" })
  c.eq(#result.notSent, 1)
  -- Stop while a reply is outstanding.
  local t2 = setup({})
  local res2
  t2.ex:run(t2.steps{ { "dispose", "boots" }, { "dispose", "box" } }, t2.check, function(x) res2 = x end)
  t2.ex:stop()
  t2.m:run()
  c.eq(t2.m.sent, { "drop 4100000015" })
  c.eq(res2.records[1].status, "unconfirmed")
  c.eq(res2.records[1].floor, true)
  c.eq(t2.ex:stop(), false, "nothing to stop")
end)

T.test("drop OK, then an unrecognized sacrifice reply: stop, item may be on the floor", function(c)
  local t = setup({
    ["drop 4100000015"] = DROP_LINE .. "\n" .. PROMPT,
    ["sacrifice 4100000015"] = "Gaia frowns upon your offering.\n" .. PROMPT,
  })
  local result
  t.ex:run(t.steps{ { "dispose", "boots" }, { "dispose", "box" } }, t.check, function(res) result = res end)
  t.m:run()
  c.eq(result.status, "anomaly")
  c.eq(t.m.sent, { "drop 4100000015", "sacrifice 4100000015" })
  c.eq(result.records[1].floor, true)
  c.eq(result.records[1].dropped, true)
  local text = table.concat(execute.summary(result), "\n")
  c.truthy(string.find(text, "DROPPED, it may still be on the floor (check `look`)", 1, true), text)
  c.eq(t.unknown[1].cmd, "sacrifice 4100000015")
  c.eq(t.unknown[1].lines, { "Gaia frowns upon your offering." })
  -- Verify: the boots are not in the inventory any more -> "may be on the floor".
  local rows = {}
  for _, r in ipairs(W.ROWS) do
    if not string.find(r, "^4100000015") then rows[#rows + 1] = r end
  end
  local v = execute.verify(result, W.scan(rows))
  c.truthy(string.find(v[1], "may be on the floor", 1, true), v[1])
end)

T.test("a drop that is not confirmed never leads to a sacrifice", function(c)
  local t = setup({ ["drop 4100000015"] = "You don't seem to have that.\n" .. PROMPT })
  local result
  t.ex:run(t.steps{ { "dispose", "boots" } }, t.check, function(res) result = res end)
  t.m:run()
  c.eq(t.m.sent, { "drop 4100000015" })
  c.eq(result.status, "anomaly")
end)

T.test("a step failing the check right before sending is skipped, nothing sent for it", function(c)
  local s = W.scan()
  local t = setup({ ["sell 4100000011"] = sold("a bright red ball", 1) }, { scan = s })
  local helm = actions.snapshot(W.row(s, ID.helm))
  local stale = actions.snapshot(W.row(s, ID.ball))
  stale.level = 99
  local result
  t.ex:run({ { kind = "sell", target = helm }, { kind = "dispose", target = helm },
    { kind = "sell", target = stale }, { kind = "destroy", target = helm },
    { kind = "sell", target = actions.snapshot(W.row(s, ID.ball)) } }, t.check, function(res) result = res end)
  t.m:run()
  c.eq(t.m.sent, { "sell 4100000011" })
  c.eq(statuses(result), { "skipped", "skipped", "skipped", "skipped", "sold" })
  c.truthy(string.find(result.records[1].reason, "owned", 1, true))
  c.eq(result.records[3].reason, "level changed")
  -- And without a check function nothing is ever sent.
  local t2 = setup({})
  t2.ex:run(t2.steps{ { "sell", "ball" } }, nil, function() end)
  t2.m:run()
  c.eq(t2.m.sent, {})
end)

T.test("sendAction: only builder output reaches send", function(c)
  local sent = {}
  local ex = execute.new{ send = function(cmd) sent[#sent + 1] = cmd end, timer = function() end }
  for _, args in ipairs({ { "destroy", 1 }, { "sell", "all" }, { "sell", "1;drop 2" }, { "unkeep", 5 },
    { "sell", -3 }, { "drop", "2.5" }, { nil, 1 } }) do
    c.eq(ex:sendAction(args[1], args[2]), nil, tostring(args[1]) .. " " .. tostring(args[2]))
  end
  c.eq(sent, {})
  c.eq(ex:sendAction("drop", 4001915203), "drop 4001915203")
  c.eq(sent, { "drop 4001915203" })
end)

T.test("verify: still there after sell, keep without K", function(c)
  local s = W.scan()
  local result = { records = {
    { status = "sold", target = actions.snapshot(W.row(s, ID.ball)) },
    { status = "kept", target = actions.snapshot(W.row(s, ID.ring)) },
    { status = "kept", target = actions.snapshot(W.row(s, ID.token)) },
  }, notSent = {} }
  local v = execute.verify(result, s)
  c.eq(v, { "a bright red ball (id 4100000011) was supposed to be gone but is still in the inventory",
    "a silver ring (id 4100000029) does not show the K flag" })
end)

-- Fixtures 10 and 11 (December 2026): the first by-id commands sent in the
-- game. The lines between "checking the item ..." and the summary are what
-- the executor saw, prompts included; replayed here line by line.
local function capturedReply(fixture, fromText, toText)
  local util = require("aard.ic_util")
  local out, on = {}, false
  for _, l in ipairs(util.toLines(T.fixture(fixture))) do
    if on and string.find(l, toText, 1, true) then break end
    if on then out[#out + 1] = l end
    if string.find(l, fromText, 1, true) then on = true end
  end
  return out
end

local LINT = { id = 4001790719, name = "Some Bellybutton lint", level = 24, type = 7, flags = {} }

local function replay(kind, lines)
  local sent = {}
  local ex = execute.new{ send = function(cmd) sent[#sent + 1] = cmd end,
    timer = function() return {} end, config = CONFIG }
  local result
  ex:run({ { kind = kind, target = actions.snapshot(LINT) } }, function() return { item = LINT } end,
    function(r) result = r end)
  for _, l in ipairs(lines) do ex:feed(l) end
  return sent, result, ex
end

T.test("fixture 10: the real `keep <id>` reply (on the prompt's line, with the NOTE) is accepted", function(c)
  local lines = capturedReply("10_keep_by_id_and_unkeep.txt", "before 'keep'", "Kept:")
  c.eq(#lines, 8, "two bare prompts, the reply on a prompt line, the NOTE, a blank, the prompt, a blank")
  local sent, _, ex = replay("keep", lines)
  c.eq(sent, { "keep 4001790719" })
  -- The reply ends at the prompt; the next step waits for actionDelayMs (timer not run here).
  c.eq(ex.job.result.records[1].status, "kept")
  c.eq(ex:wantsLines(), false)
end)

T.test("fixture 11: the real `sell <id>` reply is accepted with its gold", function(c)
  local lines = capturedReply("11_sell_by_id.txt", "before 'sell'", "Sold 1 item")
  local sent, _, ex = replay("sell", lines)
  c.eq(sent, { "sell 4001790719" })
  local r = ex.job.result.records[1]
  c.eq({ r.status, r.gold, r.keeper }, { "sold", 50, "Master Weaponsmith Xena" })
end)

T.test("fixture 10: the manual unkeep reply is not something invclean accepts", function(c)
  local line = string.match(T.fixture("10_keep_by_id_and_unkeep.txt"), "Keep status removed from [^\n]+")
  c.eq(line, "Keep status removed from Some Bellybutton lint.")
  c.eq(actions.judge("keep", LINT, { line }).outcome, "unknown")
end)

-- Fixtures 12 and 13: the rewarded sacrifice and an item that crumbles when dropped.
local PROMPT13 = "[914/914hp 664/664mn 1011/1011mv 0qt 952tnl] > "
local SUIT = { id = 4001805058, name = "a bright orange suit", level = 7, type = 7, flags = {} }

local function replayDispose(item, lines)
  local sent = {}
  local ex = execute.new{ send = function(cmd) sent[#sent + 1] = cmd end,
    timer = function() return {} end, config = CONFIG }
  ex:run({ { kind = "dispose", target = actions.snapshot(item) } }, function() return { item = item } end,
    function() end)
  for _, l in ipairs(lines) do ex:feed(l) end
  return sent, ex.job.result.records[1], ex
end

T.test("messages: rewarded sacrifice and crumble (fixtures 12, 13)", function(c)
  local messages = require("aard.ic_messages")
  local f12, f13 = T.fixture("12_manual_drop_crumble_and_rewarded_sac.txt"), T.fixture("13_dispose_by_id_rewarded.txt")
  c.eq(messages.parse(string.match(f12, "The Foundation gives you [^\n]+")),
    { kind = "sacrificed", god = "The Foundation", gold = 6, name = "a bright orange suit" })
  c.eq(messages.parse(PROMPT13 .. string.match(f13, "The Foundation gives you [^\n]+")).gold, 3)
  c.eq(messages.parse(string.match(f12, "[^\n]+ crumbles into dust%.")),
    { kind = "crumbled", name = "Some Bellybutton lint" })
  c.eq(messages.sacrificed("Gaia gives you 1 gold coin for a rock.").gold, 1, "singular (assumed)")
  c.eq(messages.sacrificed("Bob gives you a sword."), nil)
  c.eq(messages.sacrificed("You drop a rock."), nil)
end)

T.test("fixture 13: the real dispose by id (rewarded) is accepted", function(c)
  local lines = capturedReply("13_dispose_by_id_rewarded.txt", "sending 1 dispose action", "NOT CONFIRMED:")
  local sent, r = replayDispose(SUIT, lines)
  c.eq(sent, { "drop 4001805058", "sacrifice 4001805058" })
  c.eq({ r.status, r.gold, r.dropped, r.floor }, { "disposed", 3, true, nil })
  local text = table.concat(execute.summary({ records = { r }, notSent = {}, status = "ok" }), "\n")
  c.eq(text, "Dropped and sacrificed (3 gold):\n  a bright orange suit (id 4001805058): sacrificed for 3 gold")
  c.eq(actions.judge("sacrifice", { name = "a rock" },
    { "The Foundation gives you 3 gold coins for a bright orange suit." }).outcome, "unknown", "another item's reward")
end)

T.test("fixture 12: an item that crumbles on drop counts as disposed", function(c)
  local util = require("aard.ic_util")
  local all = util.toLines(T.fixture("12_manual_drop_crumble_and_rewarded_sac.txt"))
  -- "You drop ...", "... crumbles into dust.", "", prompt: what follows `drop <id>`.
  local lines = { all[2], all[3], all[4], all[5] }
  c.eq(lines[1], "You drop Some Bellybutton lint.")
  local lint = { id = 4001790720, name = "Some Bellybutton lint", level = 25, type = 7, flags = {} }
  local sent, r = replayDispose(lint, lines)
  c.eq(sent, { "drop 4001790720", "sacrifice 4001790720" }, "sacrifice sent at once, before the crumble line")
  c.eq({ r.status, r.crumbled }, { "disposed", true })
  c.truthy(string.find(table.concat(execute.summary({ records = { r }, notSent = {}, status = "ok" }), "\n"),
    "crumbled into dust when dropped", 1, true))
end)

T.test("fixtures 06 and 07: the real sell and refusal lines drive a clean run", function(c)
  local sellLine = string.match(T.fixture("06_keep_sell_session.txt"), "You sell a bright red ball[^\n]+")
  local refuseLine = string.match(T.fixture("07_unkept_and_boots_refusal.txt"), "%[[^\n]+%] > Master Weaponsmith Xena is not interested[^\n]+")
  c.truthy(refuseLine, "fixture 07 has the refusal on a prompt line")
  local ball = { id = 4100000011, name = "a bright red ball", level = 3, type = 10, flags = {} }
  local boots = { id = 3887166067, name = "Aylorian Academy training boots", level = 1, type = 7, flags = {} }
  local sent = {}
  local ex = execute.new{ send = function(cmd) sent[#sent + 1] = cmd end,
    timer = function(seconds, fn) if seconds < 1 then fn() end; return {} end, config = CONFIG }
  local result
  ex:run({ { kind = "sell", target = actions.snapshot(ball) }, { kind = "sell", target = actions.snapshot(boots) } },
    function(_, t) return { item = t.id == ball.id and ball or boots } end, function(r) result = r end)
  ex:feed(sellLine)
  ex:feed("")
  ex:feed(PROMPT13)
  ex:feed(refuseLine)
  ex:feed("")
  ex:feed(PROMPT13)
  c.eq(sent, { "sell 4100000011", "sell 3887166067" })
  c.eq({ result.records[1].status, result.records[1].gold }, { "sold", 1 })
  c.eq({ result.records[2].status, result.records[2].keeper }, { "refused", "Master Weaponsmith Xena" })
  for _, cmd in ipairs(sent) do c.eq(string.find(cmd, "^drop") or string.find(cmd, "^sacrifice"), nil, cmd) end
end)

-- Fixture 14 (0.4.0 in Mudlet): `invclean clean` sold 8 items at Xena's. The
-- first reply shares the prompt's line, the rest start on their own line.
T.test("fixture 14: the real 8-item clean run is replayed line by line", function(c)
  local f14 = T.fixture("14_clean_batch_sell.txt")
  local items = {}
  for name, lvl, id in string.gmatch(f14, "\n    ([^\n]-)  lvl (%d+)  id (%d+)") do
    items[#items + 1] = { id = tonumber(id), name = name, level = tonumber(lvl), type = 5, flags = {} }
  end
  c.eq(#items, 8, "the confirmation screen lists 8 items")
  local steps, byId = {}, {}
  for _, it in ipairs(items) do
    steps[#steps + 1] = { kind = "sell", target = actions.snapshot(it) }
    byId[it.id] = it
  end
  local sent = {}
  local ex = execute.new{ send = function(cmd) sent[#sent + 1] = cmd end,
    timer = function(seconds, fn) if seconds < 1 then fn() end; return {} end, config = CONFIG }
  local result
  ex:run(steps, function(_, t) return { item = byId[t.id] } end, function(r) result = r end)
  for _, l in ipairs(capturedReply("14_clean_batch_sell.txt", "sending 8 sell actions", "Sold 8 items")) do
    ex:feed(l)
  end
  c.truthy(result, "the run finished")
  c.eq(#sent, 8)
  local gold = 0
  for i, r in ipairs(result.records) do
    c.eq({ sent[i], r.status }, { "sell " .. string.format("%.0f", items[i].id), "sold" })
    gold = gold + r.gold
  end
  c.eq(gold, 95, "the summary's total")
  local text = table.concat(execute.summary(result), "\n")
  c.eq(string.match(f14, "Sold 8 items for 95 gold:[^\n]*\n[^%[]+"), text .. "\n", "summary matches the captured one")
end)
