-- The generated package script, run against tests/fakemudlet.lua.
local T = require("testlib")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local mock = require("mock")
local wearable = require("inveq.wearable")
local itemdata = require("inveq.itemdata")

local PROMPT = mock.PROMPT

local function responses()
  local r = {
    wearable = T.fixture("wearable.txt") .. "\n" .. PROMPT,
    eqdata = T.fixture("eqdata.txt") .. "\n" .. PROMPT,
    invdata = T.fixture("invdata.txt") .. "\n" .. PROMPT,
  }
  local wear = wearable.parse(T.fixture("wearable.txt"))
  local eq = itemdata.parseEqdata(T.fixture("eqdata.txt"), wear)
  for slot, item in pairs(eq.bySlot) do
    r["compare " .. slot .. " wearable"] = mock.noneBlock(item)
  end
  r["compare body wearable"] = T.fixture("compare_body_wearable.txt")
  r["compare lear wearable"] = PROMPT .. "Comparing worn 'x' to worn/inventory items:\n\n[ 1 items listed ]\n" .. PROMPT
  return r
end

local home = T.root .. "/build/test-home"
os.execute('rm -rf "' .. home .. '"')

local script = packager.script(T.root, "test")

local function fresh()
  local fm = fakemudlet.new{ home = home, responses = responses() }
  fm:load(script)
  return fm
end

T.test("install creates one trigger, two aliases, three event handlers", function(c)
  local fm = fresh()
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 2)
  c.eq(fm.count(fm.handlers), 3)
  c.truthy(fm.handlers["inveq/uninstall"].event == "sysUninstallPackage", "uninstall")
  c.truthy(fm.handlers["inveq/level"].event == "gmcp.char.status", "level")
  c.truthy(fm.handlers["inveq/connect"].event == "sysConnectionEvent", "connect")
  c.eq(fm.env.inveq.version, "test")
end)

T.test("running the script again leaves no duplicates", function(c)
  local fm = fresh()
  fm:load(script)
  fm:load(script)
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 2)
  c.eq(fm.count(fm.handlers), 3)
end)

T.test("uninstall removes triggers, aliases, timers, handlers and the global", function(c)
  local fm = fresh()
  fm:input("inveq scan")
  fm:run(0.5) -- mid-scan: timers are pending
  c.truthy(fm:scriptTimers() > 0, "timers pending mid-scan")
  fm:uninstall("some-other-package")
  c.truthy(fm.env.inveq ~= nil, "other package's uninstall ignored")
  fm:uninstall("aard-inveq")
  c.eq(fm.count(fm.triggers), 0)
  c.eq(fm.count(fm.aliases), 0)
  c.eq(fm.count(fm.handlers), 0)
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "inveq"), nil)
  local left = {}
  for name in pairs(fm.env.package.loaded) do left[#left + 1] = name end
  for name in pairs(fm.env.package.preload) do left[#left + 1] = name end
  c.eq(left, {})
  -- Install again after the uninstall.
  fm:load(script)
  c.eq(fm.count(fm.triggers), 1)
end)

T.test("inveq scan: summary printed, captured lines and bare prompts hidden", function(c)
  local fm = fresh()
  fm:line("You say 'hi'")
  c.eq(fm.screen[1].deleted, false, "no request pending")
  fm:input("inveq scan")
  fm:run()
  c.eq(fm.sent[1], "wearable")
  c.eq(fm.sent[#fm.sent], "invdata")
  local out = table.concat(fm.echoed)
  c.truthy(string.find(out, "inveq scan: ok, 24 slots compared, 0 errors", 1, true), "summary header")
  c.truthy(string.find(out, "body      ok            10           8", 1, true), "body row")
  local prompts, deletedPrompts, deletedData = 0, 0, 0
  for _, s in ipairs(fm.screen) do
    if s.line == PROMPT then
      prompts = prompts + 1
      if s.deleted then deletedPrompts = deletedPrompts + 1 end
    elseif string.find(s.line, "%[%d+/%d+hp") then
      c.eq(s.deleted, false, "a prompt with text after it stays: " .. s.line)
    end
    if s.line == "{eqdata}" and s.deleted then deletedData = deletedData + 1 end
  end
  c.eq(deletedPrompts, prompts - 1, "every bare prompt but the last hidden")
  c.eq(fm.screen[#fm.screen].deleted, false, "the prompt after the scan stays")
  c.eq(deletedData, 1)
  c.eq(fm.env.inveq.lastScan.status, "ok")
  c.eq(fm.lostEcho, nil, "no output echoed onto a deleted line")
end)

T.test("a capture tag on the prompt's line is cut, the prompt and other text stay", function(c)
  local fm = fresh()
  fm.responses.eqdata = PROMPT .. T.fixture("eqdata.txt") .. "\n" .. PROMPT
  fm.responses["compare head wearable"] = PROMPT .. "You have nothing worn on your head."
  fm:input("inveq scan")
  fm:run()
  local tagLine, nothingLine
  for _, s in ipairs(fm.screen) do
    if s.line == PROMPT .. "{eqdata}" then tagLine = s end
    if string.find(s.line, "nothing worn", 1, true) then nothingLine = s end
  end
  c.truthy(tagLine, "tag line seen")
  c.eq(tagLine.deleted, false)
  c.eq(tagLine.shown, PROMPT)
  c.truthy(nothingLine, "nothing-worn line seen")
  c.eq(nothingLine.deleted, false)
  c.eq(nothingLine.shown, nothingLine.line)
  c.eq(fm.env.inveq.lastScan.compares.head.status, "empty")
  c.eq(fm.lostEcho, nil)
end)

T.test("no scan running: prompts and other lines are left alone", function(c)
  local fm = fresh()
  fm:line(PROMPT)
  fm:line(PROMPT .. "{eqdata}")
  fm:line("You say 'hi'")
  for _, s in ipairs(fm.screen) do
    c.eq(s.deleted, false)
    c.eq(s.shown, s.line)
  end
end)

T.test("debug on: nothing is deleted or edited", function(c)
  local fm = fresh()
  fm.responses.eqdata = PROMPT .. T.fixture("eqdata.txt") .. "\n" .. PROMPT
  fm:input("inveq debug on")
  fm:input("inveq scan")
  fm:run()
  c.eq(fm.deleted, 0)
  c.eq(fm.edits, nil)
  c.eq(fm.env.inveq.lastScan.status, "ok")
end)

T.test("inveq stop mid-scan; inveq scan twice", function(c)
  local fm = fresh()
  fm:input("inveq scan")
  fm:input("inveq scan")
  c.truthy(string.find(table.concat(fm.echoed), "a scan is already running", 1, true), "refused")
  fm:run(1)
  fm:input("inveq stop")
  c.eq(fm.env.inveq.lastScan.status, "stopped")
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n)
end)

T.test("inveq record writes the raw reply to a file", function(c)
  local fm = fresh()
  fm:input("inveq record compare lear wearable")
  c.eq(fm.sent[#fm.sent], "compare lear wearable")
  fm:run()
  local out = table.concat(fm.echoed)
  local path = string.match(out, "saved to (%S+%.txt)")
  c.truthy(path, "path printed")
  c.truthy(string.find(path, home .. "/aard-inveq-data/recordings/", 1, true) == 1, "under profile dir")
  c.truthy(string.find(path, "_compare_lear_wearable%.txt$"), "slug")
  local f = io.open(path, "rb")
  local text = f and f:read("*a")
  if f then f:close() end
  c.eq(text, PROMPT .. "Comparing worn 'x' to worn/inventory items:\n\n[ 1 items listed ]\n")
  c.eq(fm.deleted, 0, "the reply and the closing prompt stay")
  c.eq(fm:scriptTimers(), 0, "record timer killed")
end)

T.test("inveq record: a bare prompt before the reply is hidden", function(c)
  local fm = fresh()
  fm.responses["score"] = PROMPT .. "\nYou are level 28.\n" .. PROMPT
  fm:input("inveq record score")
  fm:run()
  c.eq(fm.screen[1].deleted, true, "bare prompt hidden while recording")
  c.eq(fm.screen[2].deleted, false, "reply kept")
  c.eq(fm.screen[3].deleted, false, "closing prompt kept")
end)

-- Level-up reminder ---------------------------------------------------------

local HINT = "[inveq] you reached level 29, type eqcheck to look for upgrades"

T.test("level up: reminder on an increase, not on login or the first level", function(c)
  local fm = fresh()
  fm:gmcpStatus(28) -- first known level (login)
  fm:run()
  c.truthy(not string.find(table.concat(fm.echoed), "you reached level", 1, true), "no hint at login")
  fm:gmcpStatus(28)
  fm:run()
  c.truthy(not string.find(table.concat(fm.echoed), "you reached level", 1, true), "no change")
  fm:gmcpStatus(29)
  c.eq(fm.lineEcho, nil, "not echoed while a line is processed")
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), HINT, 1, true), "hint printed")
  -- Reconnect: the next level is a login again.
  fm.echoed = {}
  fm:raise("sysConnectionEvent")
  fm:gmcpStatus(30)
  fm:run()
  c.truthy(not string.find(table.concat(fm.echoed), "you reached level", 1, true), "no hint after reconnect")
  fm:gmcpStatus(31)
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), "you reached level 31", 1, true), "hint after reconnect")
end)

T.test("level up: a reinstall while logged in remembers the current level", function(c)
  local fm = fakemudlet.new{ home = home, responses = responses() }
  fm.env.gmcp = { char = { status = { level = 28 } } }
  fm:load(script)
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), HINT, 1, true), "hint on the first increase")
end)

T.test("level up: levelHint = false prints nothing", function(c)
  local fm = fresh()
  fm.env.inveq.config.levelHint = false
  fm:gmcpStatus(28)
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(not string.find(table.concat(fm.echoed), "you reached level", 1, true), "silent")
  fm.env.inveq.config.levelHint = true
end)

T.test("level up: no handler left after uninstall", function(c)
  local fm = fresh()
  fm:gmcpStatus(28)
  fm:uninstall("aard-inveq")
  c.eq(fm.count(fm.handlers), 0)
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(not string.find(table.concat(fm.echoed), "you reached level", 1, true), "silent")
end)

T.test("help and unknown commands print the help", function(c)
  local fm = fresh()
  fm:input("inveq")
  c.truthy(string.find(table.concat(fm.echoed), "inveq record <cmd>", 1, true), "help")
end)

-- eqcheck -------------------------------------------------------------------

local function eqResponses()
  local r = responses()
  local scanfixture = require("scanfixture")
  for slot, file in pairs(scanfixture.REAL) do
    r["compare " .. slot .. " wearable"] = T.fixture(file)
  end
  return r
end

local function freshEq(opts)
  opts = opts or {}
  local fm = fakemudlet.new{ home = opts.home or home, responses = eqResponses() }
  if opts.gmcp then fm.env.gmcp = opts.gmcp end
  fm:load(script)
  return fm
end

T.test("eqcheck prints the report after the scan, sends nothing else", function(c)
  local fm = freshEq()
  c.eq(fm:input("eqcheck"), true)
  fm:run()
  local out = table.concat(fm.echoed)
  c.truthy(string.find(out, "Upgrades (1)", 1, true), "upgrades header")
  c.truthy(string.find(out, "a constable badge (lvl 17) (35)  +25  4000199195", 1, true), "body upgrade")
  c.truthy(string.find(out, "Not checked: above", 1, true), "unchecked hint")
  c.truthy(string.find(out, "Scores use your compare settings", 1, true), "footer")
  c.eq(fm.sent[#fm.sent], "invdata", "no wear or invdetails sent")
  c.eq(#fm.links, 0, "links off by default")
  c.eq(fm.lostEcho, nil)
  c.eq(fm.env.inveq.lastAnalysis.upgrades[1].gain, 25)
end)

T.test("eqcheck with links on: the link sends wear only when clicked", function(c)
  local fm = freshEq()
  fm.env.inveq.config.links = true
  fm:input("eqcheck")
  fm:run()
  c.eq(#fm.links, 1)
  c.eq(fm.links[1].text, "[wear]")
  c.eq(fm.links[1].useCurrent, true)
  local n = #fm.sent
  c.truthy(fm.sent[n] ~= "wear 4000199195", "not sent before the click")
  fm:click(1)
  c.eq(fm.sent[n + 1], "wear 4000199195")
  fm.env.inveq.config.links = false
end)

T.test("eqcheck deep looks up carried items and reports the level source", function(c)
  local fm = freshEq{ gmcp = { char = { status = { level = 25 } } } }
  local r = fm.responses
  -- the headpiece is wearable "above" in this made-up world, level 24
  r["invdetails 4000257235"] = "{invdetails}\n{invheader}4000257235|24|Armor|24|5|above|glow, anti-good, v3||||2|||7\n{/invdetails}\n" .. PROMPT
  r["invdetails 3996327263"] = "{invdetails}\n{invheader}3996327263|29|Armor|1|1|above|||||||||50\n{/invdetails}\n" .. PROMPT
  fm:input("inveq level")
  c.truthy(string.find(table.concat(fm.echoed), "character level: 25 (gmcp.char.status.level)", 1, true), "level")
  fm:input("eqcheck deep")
  fm:run()
  local out = table.concat(fm.echoed)
  c.truthy(string.find(out, "eqcheck deep: looking up", 1, true), "start message")
  c.truthy(string.find(out, "eqcheck deep: 10 of", 1, true), "progress")
  c.truthy(string.find(out, "an ethereal headpiece (lvl 24) (7) !anti-good  4000257235", 1, true), "found, level, warning")
  c.truthy(not string.find(out, "3996327263", 1, true), "level 29 item dropped")
  c.truthy(string.find(out, "level 25: 1 item above it skipped", 1, true), "level summary")
  local invdetailsSent = 0
  for _, cmd in ipairs(fm.sent) do
    if string.find(cmd, "^invdetails ") then invdetailsSent = invdetailsSent + 1 end
    c.truthy(not string.find(cmd, "^wear "), "never wear")
  end
  c.truthy(invdetailsSent > 10, "invdetails per item")
  c.eq(fm.lostEcho, nil)
end)

T.test("inveq stop during eqcheck deep", function(c)
  local fm = freshEq()
  fm:input("eqcheck deep")
  local n0
  while true do
    fm:run(fm.now + 0.1)
    if string.find(fm.sent[#fm.sent] or "", "^invdetails") then break end
    if fm.now > 60 then break end
  end
  fm:input("inveq stop")
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), "eqcheck deep: stopped", 1, true), "stopped")
  n0 = #fm.sent
  fm:run()
  c.eq(#fm.sent, n0)
  c.eq(fm.env.inveq.scanner:isRunning(), false)
end)

T.test("settings file in the profile is loaded at startup", function(c)
  local h = T.root .. "/build/test-home-config"
  os.execute('rm -rf "' .. h .. '" && mkdir -p "' .. h .. '/aard-inveq-data"')
  local f = assert(io.open(h .. "/aard-inveq-data/config.lua", "w"))
  f:write("return { minDiff = 30, characterLevel = 12, bogus = 1 }\n")
  f:close()
  local fm = freshEq{ home = h }
  local out = table.concat(fm.echoed)
  c.truthy(string.find(out, "unknown setting 'bogus' ignored", 1, true), "warning")
  c.truthy(string.find(out, "settings loaded from", 1, true), "loaded")
  c.eq(fm.env.inveq.config.minDiff, 30)
  fm:input("inveq level")
  c.truthy(string.find(table.concat(fm.echoed), "character level: 12 (config.characterLevel)", 1, true), "fallback")
  fm:input("eqcheck")
  fm:run()
  -- 0.5.1: the fixture wears a shield, so second is skipped and nothing is left.
  c.truthy(string.find(table.concat(fm.echoed), "No upgrades: nothing you carry beats what you wear or fits an empty slot.\n"
    .. "second: skipped (a shield is worn; dual wield would remove it)\n", 1, true), "minDiff applied")
  -- A broken file: warning, defaults kept.
  f = assert(io.open(h .. "/aard-inveq-data/config.lua", "w"))
  f:write("return {\n")
  f:close()
  fm = freshEq{ home = h }
  c.truthy(string.find(table.concat(fm.echoed), "config.lua not loaded", 1, true), "error shown")
  c.eq(fm.env.inveq.config.minDiff, 1)
end)

T.test("eqcheck usage and help", function(c)
  local fm = freshEq()
  fm:input("eqcheck now")
  c.truthy(string.find(table.concat(fm.echoed), "usage: eqcheck [deep]", 1, true), "usage")
  fm:input("inveq help")
  c.truthy(string.find(table.concat(fm.echoed), "eqcheck deep", 1, true), "help")
end)
