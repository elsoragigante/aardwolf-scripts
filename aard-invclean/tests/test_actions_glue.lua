-- Session 3 through the generated package script and tests/fakemudlet.lua:
-- plan links, clicks, the confirmation flow, stop, shop refusals, the logs.
-- The fake game keeps an inventory (tests/actionworld.lua) that the by-id
-- commands change. Their replies are synthetic in the text format of
-- fixtures 06/07/08; that the game answers by-id commands the same way is an
-- ASSUMPTION (never captured).
local T = require("testlib")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local itemdata = require("invclean.itemdata")
local mock = require("mock")
local W = require("actionworld")

local PROMPT = mock.PROMPT
local ID = W.ID
local script = packager.script(T.root, "test")
local KEEPER = "Master Weaponsmith Xena"
local GOD = "The Foundation"

-- The fake game. world.rows: current top-level rows (strings).
-- world.reply[cmd] = text or function: overrides the default behaviour.
local function newWorld()
  local world = { rows = {}, reply = {}, gold = 0 }
  for _, r in ipairs(W.ROWS) do world.rows[#world.rows + 1] = r end
  local function find(idstr)
    for i, r in ipairs(world.rows) do
      if string.sub(r, 1, #idstr + 1) == idstr .. "," then return i, itemdata.parseLine(r) end
    end
  end
  function world.remove(idstr)
    local i = find(idstr)
    if i then table.remove(world.rows, i) end
  end
  function world.has(idstr) return find(idstr) ~= nil end
  function world.setFlags(idstr, flags)
    local i = find(idstr)
    world.rows[i] = (string.gsub(world.rows[i], "^(%d+),[^,]*,", "%1," .. flags .. ",", 1))
  end
  world.respond = function(cmd)
    local over = world.reply[cmd]
    if type(over) == "function" then return over(cmd) end
    if over then return over end
    return world.default(cmd)
  end
  -- What the fake game does without an override.
  world.default = function(cmd)
    if cmd == "invdata" then return W.invdataText(world.rows) .. "\n" .. PROMPT end
    if cmd == "keyring data" then return "{keyring}\n{/keyring}\n" .. PROMPT end
    if cmd == "invdata 4100000024" then return W.invdataText(W.BAG_ROWS, ID.bag) .. "\n" .. PROMPT end
    local verb, idstr = string.match(cmd, "^(%l+) (%d+)$")
    if verb == "invdetails" then
      local text = W.invdetailsText(tonumber(idstr))
      return text and (PROMPT .. text .. "\n" .. PROMPT) or nil
    end
    local _, item = find(idstr or "")
    if not item then return "You don't seem to have that.\n" .. PROMPT end
    if verb == "sell" then
      world.remove(idstr)
      local gold = math.max(1, math.floor(item.level / 2))
      world.gold = world.gold + gold
      return "You sell " .. item.name .. " to " .. KEEPER .. " for " .. gold .. " gold.\n\n" .. PROMPT
    elseif verb == "keep" then
      world.setFlags(idstr, "K")
      return "Keep status added to " .. item.name .. ".\n**NOTE: This is NOT the same as a 'keepflag' which is a trivia point\n        option that makes an item not count towards your item limit.\n\n" .. PROMPT
    elseif verb == "drop" then
      world.remove(idstr)
      world.floor = item
      return "You drop " .. item.name .. ".\n\n" .. PROMPT
    end
    return "Huh?\n" .. PROMPT
  end
  -- sacrifice works on what lies on the floor
  world.sacrifice = function(cmd)
    local idstr = string.match(cmd, "^sacrifice (%d+)$")
    local item = world.floor
    if not item or string.format("%.0f", item.id) ~= idstr then return "You don't see that here.\n" .. PROMPT end
    world.floor = nil
    return PROMPT .. GOD .. " is not impressed with " .. item.name .. ".\n" .. PROMPT
  end
  return world
end

local function home(name)
  local h = T.root .. "/build/test-actions-" .. name
  os.execute('rm -rf "' .. h .. '" && mkdir -p "' .. h .. '/aard-invclean-data"')
  local f = assert(io.open(h .. "/aard-invclean-data/rules.lua", "w"))
  f:write("return { sellTypes = { 10 } }\n")
  f:close()
  return h
end

local function fresh(name)
  local world = newWorld()
  local responses = setmetatable({}, { __index = function(_, cmd)
    if string.find(cmd, "^sacrifice ") and not world.reply[cmd] then return world.sacrifice end
    return world.respond
  end })
  local h = home(name)
  local fm = fakemudlet.new{ home = h, responses = responses }
  fm:load(script)
  return fm, world, h
end

local function out(fm) return table.concat(fm.echoed) end
local function has(fm, text) return string.find(out(fm), text, 1, true) ~= nil end

local function mutating(fm)
  local list = {}
  for _, cmd in ipairs(fm.sent) do
    if string.find(cmd, "^sell ") or string.find(cmd, "^keep ") or string.find(cmd, "^drop ")
      or string.find(cmd, "^sacrifice ") then list[#list + 1] = cmd end
  end
  return list
end

-- Index of the newest link with this label (and command substring).
local function link(fm, label, part)
  for i = #fm.links, 1, -1 do
    local l = fm.links[i]
    if l.text == label and (not part or string.find(l.command, part, 1, true)) then return i end
  end
  error("no link " .. label .. " " .. tostring(part))
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function plan(fm)
  fm:input("invclean plan")
  fm:run()
end

T.test("plan: links only where allowed, nothing mutating sent", function(c)
  local fm = fresh("links")
  plan(fm)
  local cmds = {}
  for _, l in ipairs(fm.links) do cmds[#cmds + 1] = l.text .. " " .. l.command end
  c.eq(cmds, {
    '[sell these 1] if invclean then invclean.prepare("sell") end',
    '[keep] if invclean then invclean.click("keep", "4100000011") end',
    '[dispose these 2] if invclean then invclean.prepare("dispose") end',
    '[keep] if invclean then invclean.click("keep", "4100000015") end',
    '[keep] if invclean then invclean.click("keep", "4100000017") end',
    '[keep] if invclean then invclean.click("keep", "4100000012") end',
    '[sell] if invclean then invclean.click("sell", "4100000012") end',
    '[keep] if invclean then invclean.click("keep", "4100000029") end',
    '[sell] if invclean then invclean.click("sell", "4100000029") end',
    '[keep] if invclean then invclean.click("keep", "4100000018") end',
  })
  c.eq(mutating(fm), {})
  c.truthy(has(fm, "a businesslike skirt x2  legs  lvl 22  score 10 [keep] [sell]\n"), "links on the line")
  c.truthy(fm.links[1].useCurrent, "useCurrentFormat like aard-inveq")
end)

T.test("per-item [sell] click: fresh invdata, one sell, summary, verified", function(c)
  local fm, world = fresh("click")
  plan(fm)
  local before = #fm.sent
  fm:click(link(fm, "[sell]", "4100000029"))
  fm:run()
  local after = {}
  for i = before + 1, #fm.sent do after[#after + 1] = fm.sent[i] end
  c.eq(after, { "invdata", "keyring data", "invdata 4100000024", "sell 4100000029",
    "invdata", "keyring data", "invdata 4100000024" })
  c.eq(world.has("4100000029"), false)
  c.truthy(has(fm, "Sold 1 item for 6 gold:\n"), out(fm))
  c.truthy(has(fm, "  a silver ring (id 4100000029) for 6 gold\n"))
  c.truthy(has(fm, "verified: the inventory matches the result above"))
  c.eq(fm.env.invclean.actionActive, false)
  c.eq(fm:scriptTimers(), 0)
end)

T.test("[sell these N]: confirmation screen, cancel, then confirm", function(c)
  local fm, world = fresh("batch")
  plan(fm)
  fm:click(link(fm, "[sell these 1]"))
  fm:run()
  c.eq(mutating(fm), {}, "the header link does not act")
  c.truthy(has(fm, "invclean sell: 1 item would be sent, one command per object id:\n"
    .. "  a bright red ball  lvl 3  id 4100000011  list value 3\n"
    .. "Count: 1. This will sell exactly these items.\n"
    .. "Total list value: 3 gold (from invdetails; NOT the shop price, shops pay less).\n"), out(fm))
  fm:click(link(fm, "[cancel]"))
  fm:run()
  c.truthy(has(fm, "sell batch cancelled; nothing was sent"))
  fm:input("invclean confirm")
  c.truthy(has(fm, "nothing to confirm"))
  c.eq(mutating(fm), {})
  -- Again, typed this time, and confirm by the link.
  fm:input("invclean sell")
  fm:run()
  fm:click(link(fm, "[confirm]"))
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011" })
  c.truthy(has(fm, "Sold 1 item for 1 gold:"))
  c.eq(world.gold, 1)
  -- A second confirm does nothing.
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011" })
end)

T.test("dispose batch: drop then sacrifice per item, verified", function(c)
  local fm, world = fresh("dispose")
  fm:input("invclean dispose")
  fm:run()
  c.truthy(has(fm, "invclean dispose: 2 items would be sent"))
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "drop 4100000015", "sacrifice 4100000015", "drop 4100000017", "sacrifice 4100000017" })
  c.truthy(has(fm, "Dropped and sacrificed:\n  Aylorian Academy training boots (id 4100000015)\n  a mystery box (id 4100000017)\n"))
  c.truthy(has(fm, "verified"))
  c.eq(world.has("4100000015") or world.has("4100000017"), false)
end)

T.test("dispose with a rewarded sacrifice (fixture 13's reply text)", function(c)
  local fm, world = fresh("reward")
  world.sacrifice = function(cmd)
    local item = world.floor
    world.floor = nil
    return PROMPT .. GOD .. " gives you 3 gold coins for " .. item.name .. ".\n\n" .. PROMPT
  end
  fm:input("invclean dispose")
  fm:run()
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "drop 4100000015", "sacrifice 4100000015", "drop 4100000017", "sacrifice 4100000017" })
  c.truthy(has(fm, "Dropped and sacrificed (6 gold):\n  Aylorian Academy training boots (id 4100000015): sacrificed for 3 gold\n"), out(fm))
  c.truthy(has(fm, "verified"))
  c.truthy(has(fm, "checking the 2 items against a fresh invdata"))
end)

T.test("nothing eligible: says so, sends nothing", function(c)
  local fm, world = fresh("none")
  world.remove("4100000011")
  fm:input("invclean sell")
  fm:run()
  c.truthy(has(fm, "nothing eligible to sell. Nothing sent."))
  c.eq(fm.env.invclean.pending, nil)
  c.eq(mutating(fm), {})
  fm:input("invclean sell all")
  c.truthy(has(fm, "usage: invclean sell  (no arguments"))
end)

T.test("pending batch: 60 s expiry", function(c)
  local fm = fresh("expiry")
  fm:input("invclean sell")
  fm:run()
  fm.now = fm.now + 61
  fm:input("invclean confirm")
  fm:run()
  c.truthy(has(fm, "the sell batch expired (60 s); nothing sent"), out(fm))
  c.eq(mutating(fm), {})
end)

T.test("pending batch: a fresh scan showing a change cancels it; so does the confirm's own scan", function(c)
  local fm, world = fresh("changed")
  fm:input("invclean dispose")
  fm:run()
  world.setFlags("4100000017", "K")   -- kept by hand meanwhile
  fm:input("invclean")
  fm:run()
  c.truthy(has(fm, "the pending dispose batch was cancelled, nothing was sent: a mystery box (id 4100000017): kept"), out(fm))
  fm:input("invclean confirm")
  c.truthy(has(fm, "nothing to confirm"))
  -- Changed between prepare and confirm, no scan in between.
  local fm2, world2 = fresh("changed2")
  fm2:input("invclean dispose")
  fm2:run()
  world2.remove("4100000015")
  fm2:input("invclean confirm")
  fm2:run()
  c.truthy(has(fm2, "the dispose batch is no longer valid, nothing was sent:\n"), out(fm2))
  c.truthy(has(fm2, "Aylorian Academy training boots (id 4100000015): no longer in the inventory"))
  c.eq(mutating(fm2), {})
end)

T.test("invclean stop mid-batch: nothing more is sent", function(c)
  local fm, world = fresh("stop")
  local r = io.open(T.root .. "/build/test-actions-stop/aard-invclean-data/rules.lua", "w")
  r:write("return { sellTypes = { 10 }, gearPolicy = 'sell' }\n")
  r:close()
  fm:input("invclean sell")
  fm:run()
  c.truthy(has(fm, "invclean sell: 3 items would be sent"))
  world.reply["sell 4100000011"] = function(cmd)
    fm.env.tempTimer(0.15, function() fm:input("invclean stop") end)   -- during the pause
    return world.default(cmd)
  end
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011" })
  c.truthy(has(fm, "Stopped by invclean stop."), out(fm))
  c.truthy(has(fm, "Not sent (2):\n  a businesslike skirt (id 4100000012)\n  a businesslike skirt (id 4100000013)\n"))
  c.eq(fm.env.invclean.executor:isRunning(), false)
end)

T.test("shop refusal: summary, refused.lua, next plan says DISPOSE (shop refused)", function(c)
  local fm, world, h = fresh("refused")
  world.reply["sell 4100000011"] = PROMPT .. KEEPER .. " is not interested in a bright red ball.\n\n" .. PROMPT
  fm:input("invclean sell")
  fm:run()
  fm:input("invclean confirm")
  fm:run()
  c.truthy(has(fm, "Refused by the shop (next plan: DISPOSE, shop refused):\n  a bright red ball (id 4100000011): "
    .. KEEPER .. " is not interested\n"), out(fm))
  c.truthy(has(fm, "a bright red ball (id 4100000011) was supposed to be gone") == false, "a refusal is not a failure")
  local saved = readFile(h .. "/aard-invclean-data/refused.lua")
  c.truthy(saved and string.find(saved, '["4100000011"]', 1, true), tostring(saved))
  -- A new install reads the file: the plan moves the ball to DISPOSE.
  local fm2 = fakemudlet.new{ home = h, responses = setmetatable({}, { __index = function() return world.respond end }) }
  fm2:load(script)
  plan(fm2)
  c.truthy(has(fm2, "DISPOSE (drop + sacrifice) (3) [dispose these 3]\n  a bright red ball  (shop refused) [keep]\n"), out(fm2))
  fm2:input("invclean refused")
  c.truthy(has(fm2, "shop-refused list: 1 item"))
  fm2:input("invclean refused clear")
  c.eq(readFile(h .. "/aard-invclean-data/refused.lua"), nil)
end)

T.test("not in a shop: unknown reply stops, raw lines shown, logged, unknown-replies.txt", function(c)
  local fm, world, h = fresh("noshop")
  local r = io.open(h .. "/aard-invclean-data/rules.lua", "w")
  r:write("return { sellTypes = { 10 }, gearPolicy = 'sell' }\n")
  r:close()
  world.reply["sell 4100000011"] = "You can't do that here.\n" .. PROMPT
  fm:input("invclean sell")
  fm:run()
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011" })
  c.truthy(has(fm, "Stopped: unrecognized reply after 'sell 4100000011'. Raw reply:\n  | You can't do that here.\n"), out(fm))
  local unknown = readFile(h .. "/aard-invclean-data/unknown-replies.txt")
  c.truthy(unknown and string.find(unknown, "after: sell 4100000011  (unrecognized reply)\nYou can't do that here.\n", 1, true), tostring(unknown))
  local log = readFile(h .. "/aard-invclean-data/actions.log")
  for _, want in ipairs({ "FLOW batch sell (3)", "SEND invdata", "SEND sell 4100000011", "RECV You can't do that here.",
    "STOP unrecognized reply after sell 4100000011", "RESULT Not sent (2):" }) do
    c.truthy(string.find(log, want, 1, true), want)
  end
  c.truthy(string.find(log, "^%[%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%] "), "timestamps")
  fm:input("invclean log")
  c.truthy(has(fm, "[invclean] action log: " .. h .. "/aard-invclean-data/actions.log\n"))
  c.truthy(has(fm, "SEND sell 4100000011\n"))
end)

T.test("drop OK, unrecognized sacrifice: stop, 'may still be on the floor'", function(c)
  local fm, world, h = fresh("floor")
  world.reply["sacrifice 4100000015"] = PROMPT .. "Gaia frowns upon your offering.\n" .. PROMPT
  fm:input("invclean dispose")
  fm:run()
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "drop 4100000015", "sacrifice 4100000015" })
  c.truthy(has(fm, "DROPPED, it may still be on the floor (check `look`)"), out(fm))
  c.truthy(has(fm, "is not in the inventory: it may be on the floor (check `look`)"))
  local unknown = readFile(h .. "/aard-invclean-data/unknown-replies.txt")
  c.truthy(string.find(unknown, "Gaia frowns upon your offering", 1, true), "captured for the user")
end)

T.test("invclean keep <id>: digits only; owned, kept and bag items refused", function(c)
  local fm, world = fresh("keep")
  plan(fm)   -- the helm's owner is known only from invdetails
  fm:input("invclean keep 4100000029")
  fm:run()
  c.eq(mutating(fm), { "keep 4100000029" })
  c.truthy(has(fm, "Kept:\n  a silver ring (id 4100000029)\n"), out(fm))
  c.truthy(has(fm, "verified"))
  for _, arg in ipairs({ "4100000016", "4100000025", "4100000031", "4100000029", "999" }) do
    fm:input("invclean keep " .. arg)
    fm:run()
  end
  c.eq(mutating(fm), { "keep 4100000029" }, "helm owned, token kept, earring in bag, ring now kept, unknown id")
  c.truthy(has(fm, "not sent: 4100000016: owned"), out(fm))
  for _, arg in ipairs({ "", "all", "ring", "4100000029;sell all", "4100000029 4100000011", "-1", "04100000029" }) do
    fm:input("invclean keep " .. arg)
    fm:run()
  end
  c.eq(mutating(fm), { "keep 4100000029" })
  c.truthy(has(fm, "usage: invclean keep <object id>"))
end)

T.test("stale or crafted clicks cannot bypass the checks", function(c)
  local fm, world = fresh("crafted")
  local ic = fm.env.invclean
  ic.click("sell", "4100000011")
  c.truthy(has(fm, "is not in the last plan; run invclean plan again. Nothing sent."), "no plan yet")
  plan(fm)
  -- The helm (OWNED) and the potion (CONSUMABLE) are in the plan's index; their links were never shown.
  ic.click("sell", "4100000016")
  fm:run()
  ic.click("dispose", "4100000019")
  fm:run()
  ic.click("destroy", "4100000016")
  ic.click("sell", "all")
  ic.click("sell", 4100000011)
  ic.click("sell", "4100000011 4100000012")
  fm:run()
  -- The ball's level changed since the plan.
  world.rows[1] = "4100000011,,@Ra bright red ball@w,4,10,0,-1,-1"
  ic.click("sell", "4100000011")
  fm:run()
  c.eq(mutating(fm), {})
  c.truthy(has(fm, "not sent: a gilded helm: owned"), out(fm))
  c.truthy(has(fm, "not sent: Academy Healing Potion: consumable"), out(fm))
  c.truthy(has(fm, "not sent: a bright red ball: level changed"), out(fm))
  c.truthy(has(fm, "refused: not a valid link; nothing sent"))
  c.eq(ic.actionActive, false)
end)

T.test("busy: one thing at a time; uninstall mid-batch leaves nothing", function(c)
  local fm, world = fresh("busy")
  local r = io.open(T.root .. "/build/test-actions-busy/aard-invclean-data/rules.lua", "w")
  r:write("return { sellTypes = { 10 }, gearPolicy = 'sell' }\n")
  r:close()
  fm:input("invclean sell")
  fm:run()
  fm:input("invclean confirm")
  fm:run(fm.now + 1.2)
  c.eq(fm.env.invclean.executor:isRunning(), true, "running")
  local before = #fm.sent
  fm:input("invclean keep 4100000029")
  fm:input("invclean sell")
  fm:input("invclean plan")
  fm:input("invclean deep")
  fm:input("invclean")
  c.eq(#fm.sent, before, "no scan interleaved with the running actions")
  c.truthy(has(fm, "actions are running (invclean stop aborts)"))
  fm:uninstall("aard-invclean")
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n, "nothing sent after uninstall")
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "invclean"), nil)
end)

T.test("help lists the new commands", function(c)
  local fm = fresh("help")
  fm:input("invclean help")
  for _, w in ipairs({ "invclean sell ", "invclean dispose ", "invclean confirm ", "invclean cancel ",
    "invclean keep <id>", "invclean log ", "invclean stop ", "invclean refused" }) do
    c.truthy(has(fm, w), w)
  end
end)
