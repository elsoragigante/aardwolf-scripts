-- Ported from aard-invclean 0.5.0 (tests/test_actions_glue.lua), Session C.
-- Setup changes (marked "Session C" where a test differs): the package is
-- aard-scripts on tests/icglue.lua (invmon on; data in aard-scripts-data;
-- no eqcheck answer, as the old tests had no aard-inveq); links call
-- aard.ic*; a change the player makes by hand between a list and its
-- confirm comes with its {invitem} tag (with invmon on the game prints it),
-- so the model knows; a change WITHOUT a tag is caught by the verify read
-- before the action (test_ic_verify.lua). Expectations unchanged.
-- The 0.4.0 workflow through the generated package script and
-- tests/fakemudlet.lua: plan links, keep, clean (sell only), shop refusals,
-- marks, dispose, stop, the logs.
-- The fake game keeps an inventory (tests/actionworld.lua) that the by-id
-- commands change. Their replies are synthetic in the text format of
-- fixtures 06/07/08; that the game answers by-id commands the same way is an
-- ASSUMPTION (never captured).
local T = require("testlib")
local IG = require("icglue")
local itemdata = require("aard.itemdata")
local mock = require("ic_mock")
local W = require("ic_actionworld")

local PROMPT = mock.PROMPT
local ID = W.ID
local KEEPER = "Master Weaponsmith Xena"
local GOD = "The Foundation"

-- The fake game. world.rows: current top-level rows (strings).
-- world.reply[cmd] = text or function: overrides the default behaviour.
local function newWorld()
  local world = { rows = {}, reply = {}, gold = 0, refuse = {} }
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
      if world.refuse[idstr] then
        return PROMPT .. KEEPER .. " is not interested in " .. item.name .. ".\n\n" .. PROMPT
      end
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

-- Session C setup change: the package is aard-scripts (tests/icglue.lua):
-- invmon is on, the world's changes come with their tags, the data folder is
-- aard-scripts-data, and the built-in eqcheck is taken away (these tests ran
-- without aard-inveq).
local function fresh(name, opts)
  opts = opts or {}
  local world = newWorld()
  local fm, h = IG.fresh(name, {
    respond = function(cmd)
      if string.find(cmd, "^sacrifice ") and not world.reply[cmd] then return world.sacrifice(cmd) end
      return world.respond(cmd)
    end,
    rows = function() return world.rows end,
    invmon = opts.invmon, files = opts.files, config = opts.config,
  })
  return fm, world, h
end

-- A change the player makes by hand (with invmon on, the game prints its
-- {invitem} row, synthetic): the model hears of it.
local function handKeep(fm, world, idstr)
  world.setFlags(idstr, "K")
  for _, r in ipairs(world.rows) do
    if string.sub(r, 1, #idstr + 1) == idstr .. "," then
      fm:line("{invitem}" .. require("aard.colors").strip(r))
    end
  end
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

local function marksFile(h) return readFile(h .. "/aard-scripts-data/marks.lua") end
local function loadMarks(h) return require("aard.ic_marks").load(h .. "/aard-scripts-data/marks.lua") end

local function hasDropOrSac(fm)
  for _, cmd in ipairs(fm.sent) do
    if string.find(cmd, "^drop ") or string.find(cmd, "^sacrifice ") then return true end
  end
  return false
end

-- Run `invclean <batch>` and wait for its confirmation screen.
local function prepare(fm, batch)
  fm:input("invclean " .. batch)
  fm:run()
end

T.test("plan: sections and links only where allowed; automatic marks saved; nothing mutating sent", function(c)
  local fm, _, h = fresh("links")
  plan(fm)
  local cmds = {}
  for _, l in ipairs(fm.links) do cmds[#cmds + 1] = l.text .. " " .. l.command end
  c.eq(cmds, {
    '[clean up: sell everything eligible] if aard and aard.icPrepare then aard.icPrepare("clean") end',
    '[dispose marked (2)] if aard and aard.icPrepare then aard.icPrepare("dispose") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000011") end',
    '[mark for disposal] if aard and aard.icClick then aard.icClick("mark", "4100000011") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000012") end',
    '[mark for disposal] if aard and aard.icClick then aard.icClick("mark", "4100000012") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000029") end',
    '[mark for disposal] if aard and aard.icClick then aard.icClick("mark", "4100000029") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000018") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000015") end',
    '[keep] if aard and aard.icClick then aard.icClick("keep", "4100000017") end',
  })
  c.eq(mutating(fm), {})
  c.truthy(has(fm, "MARKED FOR DISPOSAL (2)\n  Aylorian Academy training boots  (nosell) [keep]\n  a mystery box  (value 0) [keep]\n"), out(fm))
  local m = loadMarks(h)
  c.eq({ m:count(), m:get(ID.boots).reason, m:get(ID.box).reason }, { 2, "nosell", "value 0" })
  c.eq(m:get(ID.potion), nil, "the nosell potion is CONSUMABLE, never marked")
end)

T.test("[keep] on a marked item: keep sent, the mark goes away", function(c)
  local fm, world, h = fresh("keep")
  plan(fm)
  fm:click(link(fm, "[keep]", "4100000015"))
  fm:run()
  c.eq(mutating(fm), { "keep 4100000015" })
  c.truthy(has(fm, "Kept:\n  Aylorian Academy training boots (id 4100000015)\n"), out(fm))
  c.truthy(has(fm, "verified"))
  c.eq(loadMarks(h):get(ID.boots), nil)
end)

T.test("clean: confirmation screen with the gear reminder; cancel; confirm with nothing pending", function(c)
  local fm = fresh("cleanscreen")
  fm:gmcpStatus(20)
  plan(fm)
  fm:click(link(fm, "[clean up: sell everything eligible]"))
  fm:run()
  c.eq(mutating(fm), {}, "the link only opens the screen")
  c.truthy(has(fm, "invclean clean: 4 items would be offered to this shop, one sell command per object id:\n"
    .. "  SELL (1)\n    a bright red ball  lvl 3  id 4100000011  list value 3\n"
    .. "  GEAR (2)\n    a businesslike skirt  lvl 22  id 4100000012  score 10  (above your level)  list value 22\n"
    .. "    a businesslike skirt  lvl 22  id 4100000013  score 10  (above your level)  list value 22\n"
    .. "  REVIEW (1)\n    a silver ring  lvl 12  id 4100000029  list value 50\n"
    .. "Count: 4. Total list value: 97 gold (from invdetails; NOT the shop price, shops pay less).\n"
    -- 0.5.0: aard-inveq is not installed here, so the reminder is the prominent one.
    .. "!! aard-inveq not available (not installed): the gear in this list was NOT checked for upgrades. !!\n"
    .. "!! Gear is included: run eqcheck and keep your upgrades first. !!\n"), out(fm))
  c.truthy(has(fm, "[invclean] aard-inveq not available (not installed): gear was not checked for upgrades\n"
    .. "[invclean] reading the inventory for clean (read-only)\n"), "one warning line before the scan")
  fm:click(link(fm, "[cancel]"))
  c.truthy(has(fm, "clean cancelled; nothing was sent"))
  fm:input("invclean confirm")
  c.truthy(has(fm, "nothing to confirm"))
  c.eq(mutating(fm), {})
  fm:input("invclean sell")
  c.truthy(has(fm, "use invclean clean"))
  c.eq(mutating(fm), {})
end)

T.test("clean without gear (cleanGear false): no gear, no reminder", function(c)
  local fm = fresh("nogear")
  fm.env.aard.config.cleanGear = false
  prepare(fm, "clean")
  c.truthy(has(fm, "invclean clean: 2 items would be offered"), out(fm))
  c.eq(string.find(out(fm), "Gear is included", 1, true), nil)
  fm.env.aard.config.cleanReview = false
  prepare(fm, "clean")
  c.truthy(has(fm, "invclean clean: 1 item would be offered"), out(fm))
  fm.env.aard.config.cleanGear, fm.env.aard.config.cleanReview = true, true
end)

T.test("clean in a shop: one sell per item, never drop or sacrifice, sold total, verified", function(c)
  local fm, world = fresh("cleanall")
  prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013", "sell 4100000029" })
  c.eq(hasDropOrSac(fm), false)
  c.truthy(has(fm, "Sold 4 items for 29 gold:\n"), out(fm))
  c.eq(world.gold, 29)
  c.truthy(has(fm, "verified"))
  c.truthy(world.has("4100000015") and world.has("4100000017"), "marked items untouched")
end)

T.test("clean with refusals: remembered as REFUSED, listed with links, nothing dropped", function(c)
  local fm, world, h = fresh("refused")
  world.refuse["4100000029"], world.refuse["4100000013"] = true, true
  prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013", "sell 4100000029" })
  c.eq(hasDropOrSac(fm), false)
  c.truthy(has(fm, "Refused by the shop (2; kept as REFUSED, another shop may buy them):\n"), out(fm))
  c.truthy(has(fm, "REFUSED (a shop was not interested; another may buy) (2) [mark all 2 for disposal]\n"
    .. "  a businesslike skirt  refused by Master Weaponsmith Xena, 0 s ago [keep] [mark for disposal]\n"
    .. "  a silver ring  refused by Master Weaponsmith Xena, 0 s ago [keep] [mark for disposal]\n"), out(fm))
  local m = loadMarks(h)
  c.eq({ m:get(ID.ring).kind, m:get(ID.ring).keeper }, { "refused", KEEPER })
  -- A refusal only annotates: the next clean offers them again (another shop).
  world.refuse = {}
  prepare(fm, "clean")
  c.truthy(has(fm, "  REFUSED (2)\n"), out(fm))
  fm:input("invclean cancel")
  -- [mark all 2 for disposal]: a list first, then local marks only.
  local before = #fm.sent
  fm:click(link(fm, "[mark all 2 for disposal]"))
  fm:run()
  c.truthy(has(fm, "Mark 2 items refused by a shop for disposal:"), out(fm))
  fm:click(link(fm, "[confirm]"))
  fm:run()
  c.truthy(has(fm, "marked 2 items for disposal. Nothing was sent to the game"), out(fm))
  for i = before + 1, #fm.sent do
    c.truthy(not string.find(fm.sent[i], "^%l+ %d+$") or string.find(fm.sent[i], "^invd"), "only reads: " .. fm.sent[i])
  end
  m = loadMarks(h)
  c.eq({ m:get(ID.ring).kind, m:get(ID.ring).reason }, { "dispose", "refused by " .. KEEPER })
  plan(fm)
  c.truthy(has(fm, "  a silver ring  (refused by " .. KEEPER .. ") [unmark] [keep]\n"), out(fm))
  c.truthy(has(fm, "[dispose marked (4)]"))
end)

T.test("clean outside a shop: stops at the first reply, nothing further, nothing dropped", function(c)
  local fm, world, h = fresh("noshop")
  world.reply["sell 4100000011"] = "You can't do that here.\n" .. PROMPT
  prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011" })
  c.eq(hasDropOrSac(fm), false)
  c.truthy(has(fm, "Stopped: unrecognized reply after 'sell 4100000011'. Raw reply:\n  | You can't do that here.\n"), out(fm))
  c.truthy(has(fm, "Not sent (3):"))
  local unknown = readFile(h .. "/aard-scripts-data/unknown-replies.txt")
  c.truthy(unknown and string.find(unknown, "You can't do that here.", 1, true), tostring(unknown))
  local log = readFile(h .. "/aard-scripts-data/actions.log")
  for _, want in ipairs({ "FLOW batch clean (4)", "SEND invdata", "SEND sell 4100000011",
    "RECV You can't do that here.", "STOP unrecognized reply after sell 4100000011" }) do
    c.truthy(string.find(log, want, 1, true), want)
  end
  fm:input("invclean log")
  c.truthy(has(fm, "SEND sell 4100000011\n"))
end)

T.test("clean: no reply in 3 s stops; invclean stop stops; nothing further sent", function(c)
  local fm, world = fresh("timeout")
  world.reply["sell 4100000012"] = ""   -- no reply, no prompt
  prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "sell 4100000011", "sell 4100000012" })
  c.truthy(has(fm, "no reply within 3 s"), out(fm))
  local fm2, world2 = fresh("stop")
  world2.reply["sell 4100000011"] = function(cmd)
    fm2.env.tempTimer(0.15, function() fm2:input("invclean stop") end)
    return world2.default(cmd)
  end
  prepare(fm2, "clean")
  fm2:input("invclean confirm")
  fm2:run()
  c.eq(mutating(fm2), { "sell 4100000011" })
  c.truthy(has(fm2, "Stopped by invclean stop."), out(fm2))
  c.eq(fm2.env.aard.ic.executor:isRunning(), false)
end)

T.test("clean: expiry, and a change between list and confirm invalidates", function(c)
  local fm, world = fresh("expiry")
  prepare(fm, "clean")
  fm.now = fm.now + 61
  fm:input("invclean confirm")
  c.truthy(has(fm, "the clean list expired (60 s); nothing sent"), out(fm))
  prepare(fm, "clean")
  handKeep(fm, world, "4100000029")   -- Session C: with its {invitem} tag
  fm:input("invclean confirm")
  fm:run()
  c.truthy(has(fm, "the clean list is no longer valid, nothing was sent:\n"), out(fm))
  c.truthy(has(fm, "a silver ring (id 4100000029): kept"))
  c.eq(mutating(fm), {})
  -- Another scan in between cancels a pending list too.
  local fm2, world2 = fresh("expiry2")
  prepare(fm2, "dispose")
  handKeep(fm2, world2, "4100000017")   -- Session C: with its {invitem} tag
  fm2:input("invclean")
  fm2:run()
  c.truthy(has(fm2, "the pending dispose batch was cancelled, nothing was sent: a mystery box (id 4100000017): kept"), out(fm2))
end)

T.test("dispose: every marked item, drop then sacrifice, rewarded and crumble replies, marks removed", function(c)
  local fm, world, h = fresh("dispose")
  -- The boots: rewarded (fixture 13 text). The box: crumbles on drop (fixture 12 text).
  world.sacrifice = function(cmd)
    local item = world.floor
    world.floor = nil
    return PROMPT .. GOD .. " gives you 3 gold coins for " .. item.name .. ".\n\n" .. PROMPT
  end
  world.reply["drop 4100000017"] = function()
    world.remove("4100000017")
    return "You drop a mystery box.\na mystery box crumbles into dust.\n\n" .. PROMPT
  end
  world.reply["sacrifice 4100000017"] = "You don't see that here.\n" .. PROMPT
  prepare(fm, "dispose")
  c.truthy(has(fm, "invclean dispose: 2 items marked for disposal:\n"
    .. "  Aylorian Academy training boots  lvl 1  id 4100000015  (nosell)\n"
    .. "  a mystery box  lvl 5  id 4100000017  (value 0)\n"
    .. "Count: 2. These items will be dropped and sacrificed. This cannot be undone.\n"), out(fm))
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "drop 4100000015", "sacrifice 4100000015", "drop 4100000017", "sacrifice 4100000017" })
  c.truthy(has(fm, "Dropped and sacrificed (3 gold):\n"
    .. "  Aylorian Academy training boots (id 4100000015): sacrificed for 3 gold\n"
    .. "  a mystery box (id 4100000017): crumbled into dust when dropped\n"), out(fm))
  c.truthy(has(fm, "verified"))
  c.eq(loadMarks(h):count(), 0)
end)

T.test("dispose: unrecognized sacrifice reply stops, 'may still be on the floor', mark kept", function(c)
  local fm, world, h = fresh("floor")
  world.reply["sacrifice 4100000015"] = PROMPT .. "Gaia frowns upon your offering.\n" .. PROMPT
  prepare(fm, "dispose")
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), { "drop 4100000015", "sacrifice 4100000015" })
  c.truthy(has(fm, "DROPPED, it may still be on the floor (check `look`)"), out(fm))
  c.truthy(world.has("4100000017"), "the next item was not touched")
  c.truthy(loadMarks(h):get(ID.box), "the untouched item keeps its mark")
end)

T.test("dispose: an item kept since the list is not disposed", function(c)
  local fm, world = fresh("disposekept")
  prepare(fm, "dispose")
  handKeep(fm, world, "4100000015")   -- Session C: with its {invitem} tag
  fm:input("invclean confirm")
  fm:run()
  c.eq(mutating(fm), {})
  c.truthy(has(fm, "Aylorian Academy training boots (id 4100000015): kept"), out(fm))
end)

T.test("mark / unmark / keep by id: same checks, marking sends nothing", function(c)
  local fm, world, h = fresh("mark")
  plan(fm)
  local function reads()
    for _, cmd in ipairs(fm.sent) do
      -- Session C: the first plan's seeding scan also reads eqdata
      c.truthy(cmd == "invdata" or cmd == "keyring data" or cmd == "eqdata" or string.find(cmd, "^invd"), "read only: " .. cmd)
    end
  end
  fm:input("invclean mark 4100000029")
  fm:run()
  c.truthy(has(fm, "marked for disposal: a silver ring (id 4100000029). Nothing was sent to the game."), out(fm))
  c.eq(loadMarks(h):get(ID.ring).reason, "user")
  fm:input("invclean unmark 4100000029")
  fm:run()
  c.truthy(has(fm, "unmarked: a silver ring (id 4100000029)."))
  c.eq(loadMarks(h):get(ID.ring), nil)
  for _, case in ipairs({ { "mark", "4100000016", "owned" }, { "mark", "4100000019", "consumable" },
    { "mark", "4100000018", "unknown" }, { "mark", "4100000025", "kept" }, { "mark", "4100000031", "now inside a bag" },
    { "mark", "4100000015", "already marked" }, { "unmark", "4100000015", "marked automatically (nosell)" },
    { "unmark", "4100000011", "not marked" }, { "mark", "999", "no longer in the inventory" } }) do
    fm:input("invclean " .. case[1] .. " " .. case[2])
    fm:run()
    c.truthy(has(fm, case[3]), case[1] .. " " .. case[2] .. " -> " .. case[3])
  end
  for _, arg in ipairs({ "", "all", "ring", "4100000029;sell all", "-1", "4100000029 4100000011" }) do
    fm:input("invclean mark " .. arg)
  end
  c.truthy(has(fm, "usage: invclean mark <object id>"))
  reads()
  c.eq(mutating(fm), {})
  -- keep by id still works and clears a mark.
  fm:input("invclean mark 4100000011")
  fm:run()
  fm:input("invclean keep 4100000011")
  fm:run()
  c.eq(mutating(fm), { "keep 4100000011" })
  c.eq(loadMarks(h):get(ID.ball), nil)
end)

T.test("invclean marks: counts per reason; clear needs a typed confirm", function(c)
  local fm, _, h = fresh("marks")
  plan(fm)
  fm:input("invclean mark 4100000029")
  fm:run()
  fm:input("invclean marks")
  c.truthy(has(fm, "marks: 3 (" .. h .. "/aard-scripts-data/marks.lua)\n"), out(fm))
  c.truthy(has(fm, "[invclean]   marked for disposal, nosell: 1\n[invclean]   marked for disposal, user: 1\n"
    .. "[invclean]   marked for disposal, value 0: 1\n[invclean]   refused by a shop (not marked): 0\n"), out(fm))
  fm:input("invclean marks clear")
  c.truthy(has(fm, "Type: invclean marks clear confirm"))
  c.truthy(marksFile(h), "not deleted yet")
  fm:input("invclean marks clear confirm")
  c.eq(marksFile(h), nil)
  c.eq(fm.env.aard.ic.marks:count(), 0)
end)

T.test("marks.lua corrupt: one warning, start empty, rewritten on the next change", function(c)
  -- Session C setup: the file is written before the load by the harness
  local fm, _, h = fresh("corrupt", { files = { ["aard-scripts-data/marks.lua"] = "return { this is not lua" } })
  plan(fm)
  local _, n = string.gsub(out(fm), "marks.lua unreadable", "")
  c.eq(n, 1, "exactly one warning")
  c.eq(loadMarks(h):count(), 2, "rewritten with the automatic marks")
end)

T.test("stale or crafted clicks cannot bypass the checks", function(c)
  local fm, world = fresh("crafted")
  -- Session C setup: the links' entry points are aard.icClick (ic.actionActive below)
  local ic = { click = fm.env.aard.icClick }
  ic.click("keep", "4100000011")
  c.truthy(has(fm, "is not in the last plan; run invclean plan again. Nothing sent."), "no plan yet")
  plan(fm)
  ic.click("keep", "4100000016")
  fm:run()
  ic.click("mark", "4100000019")
  fm:run()
  ic.click("unmark", "4100000015")
  fm:run()
  ic.click("dispose", "4100000011")
  fm:run()
  ic.click("sell", "4100000016")
  fm:run()
  for _, bad in ipairs({ { "destroy", "4100000016" }, { "sell", "all" }, { "keep", 4100000011 },
    { "keep", "4100000011 4100000012" } }) do
    ic.click(bad[1], bad[2])
  end
  world.rows[1] = "4100000011,,@Ra bright red ball@w,4,10,0,-1,-1"
  ic.click("keep", "4100000011")
  fm:run()
  c.eq(mutating(fm), {})
  c.truthy(has(fm, "not done: a gilded helm: owned"), out(fm))
  c.truthy(has(fm, "not done: Academy Healing Potion: consumable"), out(fm))
  c.truthy(has(fm, "not done: Aylorian Academy training boots: marked automatically"), out(fm))
  c.truthy(has(fm, "not done: a bright red ball: not marked for disposal"), out(fm))
  c.truthy(has(fm, "not done: a bright red ball: level changed"), out(fm))
  c.truthy(has(fm, "refused: not a valid link; nothing sent"))
  c.eq(fm.env.aard.ic.actionActive, false)
end)

T.test("busy: one thing at a time; uninstall mid-run leaves nothing", function(c)
  local fm = fresh("busy")
  prepare(fm, "clean")
  fm:input("invclean confirm")
  fm:run(fm.now + 1.2)
  c.eq(fm.env.aard.ic.executor:isRunning(), true, "running")
  local before = #fm.sent
  for _, cmd in ipairs({ "invclean keep 4100000029", "invclean mark 4100000029", "invclean clean",
    "invclean dispose", "invclean plan", "invclean deep", "invclean" }) do
    fm:input(cmd)
  end
  c.eq(#fm.sent, before, "nothing interleaved with the running actions")
  c.truthy(has(fm, "actions are running (invclean stop aborts)"))
  fm:uninstall("aard-scripts")
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n, "nothing sent after uninstall")
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "aard"), nil)
end)

T.test("help: the 7-step workflow and the commands in plain language", function(c)
  local fm = fresh("help")
  fm:input("invclean help")
  for _, w in ipairs({ "1 hunt", "eqcheck", "4 at a shop: invclean clean", "5 look at what this shop REFUSED",
    "7 invclean dispose", "invclean plan [all]", "invclean clean ", "invclean mark <id>", "invclean unmark <id>",
    "invclean dispose ", "invclean keep <id>", "invclean marks [clear]", "invclean stop ", "invclean log " }) do
    c.truthy(has(fm, w), w)
  end
end)
