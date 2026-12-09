-- aard-inveq's glue tests, ported onto aard-scripts' package script
-- (Session B). The game is aard-inveq's recorded character (tests/eqworld.lua);
-- the first prompt turns invmon on (events mode) unless a test says otherwise.
--
-- Setup changes from aard-inveq (expectations kept unless noted):
--   * eqdata/invdata come from the model: the first eqcheck seeds it (invdata,
--     eqdata, keyring data, invdata <bag>), so the sweep's last command is a
--     compare, not invdata.
--   * counts: aard-scripts' own `aard` alias and handlers come with eqcheck's.
--   * the global is the `inveq` shim; inveq.lastScan & co. are aard.eq.lastScan.
--   * noted below: the [wear] click re-reads invdata first (verify); a tag on
--     the prompt's line during our read deletes the line (0.1.1); recordings
--     are read-only commands and go to aard-scripts-data/recordings.
local T = require("testlib")
local EG = require("eqglue")
local EW = require("eqworld")

local PROMPT = EG.PROMPT
local fresh = EG.fresh
local has = EG.has

T.test("install creates one trigger, two aliases, three event handlers", function(c)
  local fm = fresh("install")
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 4, "aard, eqcheck, inveq, invclean (Session C)")
  c.eq(fm.count(fm.handlers), 4, "uninstall, level, disconnect, connect")
  c.truthy(fm.handlers["aard/uninstall"].event == "sysUninstallPackage", "uninstall")
  c.truthy(fm.handlers["aard/level"].event == "gmcp.char.status", "level")
  c.truthy(fm.handlers["aard/connect"].event == "sysConnectionEvent", "connect")
  c.eq(fm.env.aard.version, "test")
  -- Session C: no shim without the old aard-invclean (test_ic_coexist.lua)
  c.eq(rawget(fm.env, "inveq"), nil)
  c.eq(fm.env.aard.eq.api.public.version, 1)
end)

T.test("running the script again leaves no duplicates", function(c)
  local fm = fresh("reload")
  fm:load(EG.script())
  fm:load(EG.script())
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 4)
  c.eq(fm.count(fm.handlers), 4)
  c.eq(rawget(fm.env, "inveq"), nil, "Session C: no shim without the old aard-invclean")
end)

T.test("uninstall removes triggers, aliases, timers, handlers and the global", function(c)
  local fm = fresh("uninstall")
  fm:input("inveq scan")
  fm:run(fm.now + 0.5) -- mid-scan: timers are pending
  c.truthy(fm:scriptTimers() > 0, "timers pending mid-scan")
  fm:uninstall("some-other-package")
  c.truthy(fm.env.aard ~= nil, "other package's uninstall ignored")
  fm:uninstall("aard-scripts")
  c.eq(fm.count(fm.triggers), 0)
  c.eq(fm.count(fm.aliases), 0)
  c.eq(fm.count(fm.handlers), 0)
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "inveq"), nil)
  c.eq(rawget(fm.env, "aard"), nil)
  local left = {}
  for name in pairs(fm.env.package.loaded) do left[#left + 1] = name end
  for name in pairs(fm.env.package.preload) do left[#left + 1] = name end
  c.eq(left, {})
  fm:load(EG.script())
  c.eq(fm.count(fm.triggers), 1)
  c.truthy(fm.env.aard.eq ~= nil, "Session C: the module again (no shim without the old aard-invclean)")
end)

T.test("inveq scan: summary printed, captured lines and bare prompts hidden", function(c)
  local fm = fresh("scan")
  fm:line("You say 'hi'")
  c.eq(fm.screen[1].deleted, false, "no request pending")
  fm:input("inveq scan")
  fm:run()
  c.eq(fm.sent[1], "invdata", "the model is seeded first")
  c.truthy(#fm.sent > 24, "compares sent")
  c.eq(fm.sent[#fm.sent], "compare float wearable")
  local out = EG.echoed(fm)
  c.truthy(string.find(out, "inveq scan: ok, 24 slots compared, 0 errors", 1, true), "summary header")
  c.truthy(string.find(out, "body      ok            10           8", 1, true), "body row")
  local prompts, deletedPrompts, deletedData = 0, 0, 0
  for _, s in ipairs(fm.screen) do
    if string.find(s.line, "^%[%d+/%d+hp [^%]]*%] >%s*$") then
      prompts = prompts + 1
      if s.deleted then deletedPrompts = deletedPrompts + 1 end
    elseif string.find(s.line, "%[%d+/%d+hp") and not string.find(s.line, "{") then
      c.eq(s.deleted, false, "a prompt with text after it stays: " .. s.line)
    end
    if s.line == "{eqdata}" and s.deleted then deletedData = deletedData + 1 end
  end
  c.eq(deletedPrompts, prompts - 1, "every bare prompt but the last hidden")
  c.eq(fm.screen[#fm.screen].deleted, false, "the prompt after the scan stays")
  c.eq(deletedData, 1)
  c.eq(fm.env.aard.eq.lastScan.status, "ok")
  c.eq(fm.lostEcho, nil, "no output echoed onto a deleted line")
end)

T.test("a capture tag on the prompt's line is cut, the prompt and other text stay", function(c)
  local fm = fresh("tagline", { responses = {
    eqdata = PROMPT .. EW.eqdataText() .. "\n" .. PROMPT,
    ["compare head wearable"] = PROMPT .. "You have nothing worn on your head.",
  } })
  fm:input("inveq scan")
  fm:run()
  local tagLine, nothingLine
  for _, s in ipairs(fm.screen) do
    if s.line == PROMPT .. "{eqdata}" then tagLine = s end
    if string.find(s.line, "nothing worn", 1, true) then nothingLine = s end
  end
  c.truthy(tagLine, "tag line seen")
  -- Changed in aard-scripts 0.1.1: during our own read the whole line goes.
  c.eq(tagLine.deleted, true)
  c.truthy(nothingLine, "nothing-worn line seen")
  c.eq(nothingLine.deleted, false)
  c.eq(nothingLine.shown, nothingLine.line)
  c.eq(fm.env.aard.eq.lastScan.compares.head.status, "empty")
  c.eq(fm.lostEcho, nil)
end)

T.test("no scan running: prompts and other lines are left alone", function(c)
  local fm = fresh("idle")
  fm:line(PROMPT)
  fm:line(PROMPT .. "{eqdata}")
  fm:line("You say 'hi'")
  for _, s in ipairs(fm.screen) do
    c.eq(s.deleted, false)
    c.eq(s.shown, s.line)
  end
end)

T.test("debug on: nothing is deleted or edited", function(c)
  local fm = fresh("debug", { responses = { eqdata = PROMPT .. EW.eqdataText() .. "\n" .. PROMPT } })
  fm:input("inveq debug on")
  fm.deleted = 0
  fm:input("inveq scan")
  fm:run()
  c.eq(fm.deleted, 0)
  c.eq(fm.edits, nil)
  c.eq(fm.env.aard.eq.lastScan.status, "ok")
end)

T.test("inveq stop mid-scan; inveq scan twice", function(c)
  local fm = fresh("stop")
  fm:input("inveq scan")
  fm:input("inveq scan")
  c.truthy(has(fm, "a scan is already running"), "refused")
  fm:run(fm.now + 1)
  fm:input("inveq stop")
  fm:run()
  c.eq(fm.env.aard.eq.lastScan.status, "stopped")
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n)
end)

T.test("inveq record writes the raw reply to a file", function(c)
  local fm, home = fresh("record", { responses = {
    ["compare lear wearable"] = PROMPT .. "Comparing worn 'x' to worn/inventory items:\n\n[ 1 items listed ]\n" .. PROMPT,
  } })
  fm.deleted = 0
  fm:input("inveq record compare lear wearable")
  c.eq(fm.sent[#fm.sent], "compare lear wearable")
  fm:run()
  local out = EG.echoed(fm)
  local path = string.match(out, "saved to (%S+%.txt)")
  c.truthy(path, "path printed")
  -- Session B: the folder is aard-scripts-data/recordings.
  c.truthy(path and string.find(path, home .. "/aard-scripts-data/recordings/", 1, true) == 1, "under profile dir")
  c.truthy(path and string.find(path, "_compare_lear_wearable%.txt$"), "slug")
  local f = path and io.open(path, "rb")
  local text = f and f:read("*a")
  if f then f:close() end
  c.eq(text, PROMPT .. "Comparing worn 'x' to worn/inventory items:\n\n[ 1 items listed ]\n")
  c.eq(fm.deleted, 0, "the reply and the closing prompt stay")
  c.eq(fm:scriptTimers(), 0, "record timer killed")
end)

T.test("inveq record: a bare prompt before the reply is hidden", function(c)
  -- Session B: only read-only commands are recorded (was `score`).
  local fm = fresh("record2", { responses = { wearable = PROMPT .. "\nYou are level 28.\n" .. PROMPT } })
  fm:input("inveq record wearable")
  fm:run()
  c.eq(fm.screen[1].deleted, true, "bare prompt hidden while recording")
  c.eq(fm.screen[2].deleted, false, "reply kept")
  c.eq(fm.screen[3].deleted, false, "closing prompt kept")
end)

T.test("record: anything but a read-only command is refused, nothing sent", function(c)
  local fm = fresh("record3")
  for _, cmd in ipairs({ "aard record score", "inveq record drop all", "aard record wear 1",
    "aard record invmon", "aard record" }) do
    fm:input(cmd)
  end
  fm:run()
  c.eq(fm.sent, {})
  c.truthy(has(fm, "only read-only commands can be recorded"), "explained")
end)

-- Level-up reminder ---------------------------------------------------------

local HINT = "[inveq] you reached level 29, type eqcheck to look for upgrades"

T.test("level up: reminder on an increase, not on login or the first level", function(c)
  local fm = fresh("level")
  fm:gmcpStatus(28) -- first known level (login)
  fm:run()
  c.truthy(not has(fm, "you reached level"), "no hint at login")
  fm:gmcpStatus(28)
  fm:run()
  c.truthy(not has(fm, "you reached level"), "no change")
  fm:gmcpStatus(29)
  c.eq(fm.lineEcho, nil, "not echoed while a line is processed")
  fm:run()
  c.truthy(has(fm, HINT), "hint printed")
  fm.echoed = {}
  fm:raise("sysConnectionEvent")
  fm:gmcpStatus(30)
  fm:run()
  c.truthy(not has(fm, "you reached level"), "no hint after reconnect")
  fm:gmcpStatus(31)
  fm:run()
  c.truthy(has(fm, "you reached level 31"), "hint after reconnect")
end)

T.test("level up: a reinstall while logged in remembers the current level", function(c)
  local fm = fresh("level2", { gmcp = { char = { status = { level = 28 } } } })
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(has(fm, HINT), "hint on the first increase")
end)

T.test("level up: levelHint = false prints nothing", function(c)
  local fm = fresh("level3")
  fm.env.aard.config.levelHint = false
  fm:gmcpStatus(28)
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(not has(fm, "you reached level"), "silent")
end)

T.test("level up: no handler left after uninstall", function(c)
  local fm = fresh("level4")
  fm:gmcpStatus(28)
  fm:uninstall("aard-scripts")
  c.eq(fm.count(fm.handlers), 0)
  fm:gmcpStatus(29)
  fm:run()
  c.truthy(not has(fm, "you reached level"), "silent")
end)

T.test("help and unknown commands print the help", function(c)
  local fm = fresh("help")
  fm:input("inveq")
  c.truthy(has(fm, "inveq record <cmd>"), "help")
end)

-- eqcheck -------------------------------------------------------------------

T.test("eqcheck prints the report after the scan, sends nothing else", function(c)
  local fm = fresh("eqcheck")
  c.eq(fm:input("eqcheck"), true)
  fm:run()
  local out = EG.echoed(fm)
  c.truthy(string.find(out, "Upgrades (1)", 1, true), "upgrades header")
  c.truthy(string.find(out, "a constable badge (lvl 17) (35)  +25  4000199195", 1, true), "body upgrade")
  c.truthy(string.find(out, "Not checked: above", 1, true), "unchecked hint")
  c.truthy(string.find(out, "Scores use your compare settings", 1, true), "footer")
  for _, cmd in ipairs(fm.sent) do
    c.truthy(not string.find(cmd, "^wear ") and not string.find(cmd, "^invdetails"), "no wear or invdetails sent")
  end
  c.eq(#fm.links, 0, "links off by default")
  c.eq(fm.lostEcho, nil)
  c.eq(fm.env.aard.eq.lastAnalysis.upgrades[1].gain, 25)
end)

T.test("eqcheck with links on: the link sends wear only when clicked", function(c)
  local fm = fresh("links", { config = "return { links = true }\n" })
  fm:input("eqcheck")
  fm:run()
  c.eq(#fm.links, 1)
  c.eq(fm.links[1].text, "[wear]")
  c.eq(fm.links[1].useCurrent, true)
  c.eq(fm.links[1].hint, "Click to send: wear 4000199195")
  local n = #fm.sent
  c.truthy(fm.sent[n] ~= "wear 4000199195", "not sent before the click")
  fm:click(1)
  fm:run()
  -- Session B: the click re-reads the inventory (verify) before it sends.
  c.eq(fm.sent[n + 1], "invdata")
  c.eq(fm.sent[n + 2], "wear 4000199195")
  c.eq(#fm.sent, n + 2)
end)

T.test("eqcheck deep looks up carried items and reports the level source", function(c)
  local fm = fresh("deep", { gmcp = { char = { status = { level = 25 } } }, responses = {
    -- the headpiece is wearable "above" in this made-up world, level 24
    ["invdetails 4000257235"] = "{invdetails}\n{invheader}4000257235|24|Armor|24|5|above|glow, anti-good, v3||||2|||7\n{/invdetails}\n" .. PROMPT,
    ["invdetails 3996327263"] = "{invdetails}\n{invheader}3996327263|29|Armor|1|1|above|||||||||50\n{/invdetails}\n" .. PROMPT,
  } })
  fm:input("inveq level")
  c.truthy(has(fm, "character level: 25 (gmcp.char.status.level)"), "level")
  fm:input("eqcheck deep")
  fm:run()
  local out = EG.echoed(fm)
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
  local fm = fresh("deepstop")
  fm:input("eqcheck deep")
  local t0 = fm.now
  while true do
    fm:run(fm.now + 0.1)
    if string.find(fm.sent[#fm.sent] or "", "^invdetails") then break end
    if fm.now > t0 + 60 then break end
  end
  fm:input("inveq stop")
  fm:run()
  c.truthy(has(fm, "eqcheck deep: stopped"), "stopped")
  local n0 = #fm.sent
  fm:run()
  c.eq(#fm.sent, n0)
  c.eq(fm.env.aard.eq.scanner:isRunning(), false)
end)

T.test("settings file in the profile is loaded at startup", function(c)
  -- Session B: the file is aard-scripts-data/config.lua (aard-inveq's is
  -- imported once, see test_eq_cache.lua).
  local fm = fresh("config", { config = "return { minDiff = 30, characterLevel = 12, bogus = 1 }\n" })
  c.truthy(has(fm, "unknown setting 'bogus' ignored"), "warning")
  c.truthy(has(fm, "settings loaded from"), "loaded")
  c.eq(fm.env.aard.config.minDiff, 30)
  fm:input("inveq level")
  c.truthy(has(fm, "character level: 12 (config.characterLevel)"), "fallback")
  fm:input("eqcheck")
  fm:run()
  -- 0.5.1: the fixture wears a shield, so second is skipped and nothing is left.
  c.truthy(has(fm, "No upgrades: nothing you carry beats what you wear or fits an empty slot.\n"
    .. "second: skipped (a shield is worn; dual wield would remove it)\n"), "minDiff applied")
  local fm2 = fresh("config2", { config = "return {\n" })
  c.truthy(has(fm2, "config.lua not loaded"), "error shown")
  c.eq(fm2.env.aard.config.minDiff, 1)
end)

T.test("eqcheck usage and help", function(c)
  local fm = fresh("usage")
  fm:input("eqcheck now")
  -- Session B: eqcheck fresh is new.
  c.truthy(has(fm, "usage: eqcheck [deep|fresh]"), "usage")
  fm:input("inveq help")
  c.truthy(has(fm, "eqcheck deep"), "help")
end)
