-- The generated package script, run against tests/fakemudlet.lua: install,
-- uninstall, and a replay of fixture 01 line by line through the capture.
local T = require("testlib")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local mock = require("mock")

local PROMPT = mock.PROMPT

-- Replay: the fake game answers each command with a whole fixture file,
-- delivered line by line (command echoes, prompts, the other blocks and the
-- inv filter output included). The capture must pick out its own block.
local function responses()
  return {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
end

local home = T.root .. "/build/test-home"
os.execute('rm -rf "' .. home .. '"')

local script = packager.script(T.root, "test")

local function fresh(opts)
  local fm = fakemudlet.new{ home = (opts and opts.home) or home, responses = responses() }
  fm:load(script)
  return fm
end

local function out(fm) return table.concat(fm.echoed) end

T.test("install creates one trigger, one alias, one event handler", function(c)
  local fm = fresh()
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 1)
  c.eq(fm.count(fm.handlers), 1)
  c.eq(fm.handlers["invclean/uninstall"].event, "sysUninstallPackage")
  c.eq(fm.env.invclean.version, "test")
  c.eq(fm.sent, {}, "nothing sent at install")
end)

T.test("running the script again leaves no duplicates", function(c)
  local fm = fresh()
  fm:load(script)
  fm:load(script)
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 1)
  c.eq(fm.count(fm.handlers), 1)
end)

T.test("uninstall mid-scan removes triggers, aliases, timers, handlers and the global", function(c)
  local fm = fresh()
  fm:input("invclean")
  fm:run(0.2)
  c.truthy(fm:scriptTimers() > 0, "timers pending mid-scan")
  fm:uninstall("aard-inveq")
  c.truthy(fm.env.invclean ~= nil, "another package's uninstall is ignored")
  fm:uninstall("aard-invclean")
  c.eq(fm.count(fm.triggers), 0)
  c.eq(fm.count(fm.aliases), 0)
  c.eq(fm.count(fm.handlers), 0)
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "invclean"), nil)
  local left = {}
  for name in pairs(fm.env.package.loaded) do left[#left + 1] = name end
  for name in pairs(fm.env.package.preload) do left[#left + 1] = name end
  c.eq(left, {})
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n, "nothing sent after uninstall")
  fm:load(script)
  c.eq(fm.count(fm.triggers), 1, "reinstall works")
end)

T.test("replay of fixture 01: report data model and printed report", function(c)
  local fm = fresh()
  fm:input("invclean")
  fm:run()
  c.eq(fm.sent, { "invdata", "keyring data", "invdata 3887193971" })
  local ic = fm.env.invclean
  c.eq(ic.lastScan.status, "ok")
  local m = ic.lastModel
  c.eq(m.totals, { carried = 12, kept = 2, unkept = 10, inContainers = 6, keys = 6 })
  local groups = {}
  for _, g in ipairs(m.groups) do groups[#groups + 1] = g.typeName .. " " .. g.count end
  c.eq(groups, { "Treasure 2", "Potion 6", "Container 1", "Food 2", "Boat 1" })
  c.eq(m.groups[3].entries[1].contents.count, 6)
  c.eq(m.keys[1].name, "a gate key")
  c.eq(m.keys[6].timer, 1194239)
  local text = out(fm)
  c.truthy(string.find(text, "[invclean] reading inventory, keyring and containers", 1, true), "start")
  c.truthy(string.find(text, "Potion (6)\n", 1, true), "group header")
  c.truthy(string.find(text, "  Academy Healing Potion x2 [H]\n", 1, true), "merged entry")
  c.truthy(string.find(text, "Totals: 12 carried, 2 kept, 10 unkept, 6 in containers, 6 keys", 1, true), "footer")
  c.truthy(not string.find(text, "{invdata", 1, true), "no raw tags in the report")
  c.eq(fm.lostEcho, nil, "no output echoed onto a deleted line")
  c.truthy(#fm.colors > 0, "colored output")
end)

T.test("replay: captured lines and bare prompts hidden, other text kept", function(c)
  local fm = fresh()
  fm:line("You say 'hi'")
  c.eq(fm.screen[1].deleted, false, "nothing pending")
  fm:input("invclean")
  fm:run()
  local seen = {}
  for _, s in ipairs(fm.screen) do
    local key = s.line
    seen[key] = seen[key] or {}
    seen[key][#seen[key] + 1] = s
  end
  -- The {invdata} block of the first reply is hidden; the copies in later
  -- replies (not waited for then) stay.
  c.eq(seen["{invdata}"][1].deleted, true)
  c.eq(seen["{invdata}"][2].deleted, false)
  c.eq(seen["3887164449,H,@YAcademy Healing Potion@w,1,8,0,-1,-1"][1].deleted, true)
  c.eq(seen["{invdata 3887193971}"][1].deleted, true)
  -- The keyring tag shares the prompt's line: in the first reply (not wanted)
  -- it stays whole; in the second the tag is cut and the prompt stays.
  local tagLine = PROMPT .. "{keyring}"
  c.eq(seen[tagLine][1].shown, tagLine)
  c.eq(seen[tagLine][2].deleted, false)
  c.eq(seen[tagLine][2].shown, PROMPT)
  c.eq(seen["4000542722,,a small golden key,1,13,0,-1,1194215"][2].deleted, true)
  -- Lines with other text are never touched.
  for _, s in ipairs(fm.screen) do
    if string.find(s.line, "Your keyring holds", 1, true)
      or string.find(s.line, "Items on Keyring", 1, true)
      or string.find(s.line, "not a valid inventory filter", 1, true)
      or s.line == "keyring list" then
      c.eq(s.deleted, false, s.line)
      c.eq(s.shown, s.line, s.line)
    end
  end
  c.eq(fm.screen[#fm.screen].deleted, false, "the last prompt stays")
end)

T.test("no scan running: prompts and tags are left alone", function(c)
  local fm = fresh()
  fm:line(PROMPT)
  fm:line(PROMPT .. "{keyring}")
  fm:line("{invdata}")
  for _, s in ipairs(fm.screen) do
    c.eq(s.deleted, false)
    c.eq(s.shown, s.line)
  end
end)

T.test("debug on: nothing hidden, sends and captures echoed", function(c)
  local fm = fresh()
  fm:input("invclean debug on")
  fm:input("invclean")
  fm:run()
  c.eq(fm.deleted, 0)
  c.eq(fm.edits, nil)
  local text = out(fm)
  c.truthy(string.find(text, "[invclean] debug sent: invdata\n", 1, true), "sent")
  c.truthy(string.find(text, "[invclean] debug captured: keyring data: ok, 6 rows", 1, true), "captured")
  c.truthy(string.find(text, "[invclean] debug captured: invdata 3887193971: ok, 6 rows", 1, true), "captured bag")
  fm:input("invclean debug off")
  c.eq(fm.env.invclean.debug, false)
end)

T.test("timeouts end cleanly with a report", function(c)
  local fm = fresh()
  fm.responses["keyring data"] = nil
  fm.responses["invdata 3887193971"] = nil
  fm:input("invclean")
  fm:run()
  local text = out(fm)
  c.truthy(string.find(text, "error: keyring data: timeout", 1, true), "keyring timeout")
  c.truthy(string.find(text, "contents not read (timeout)", 1, true), "bag timeout")
  c.truthy(string.find(text, "Totals: 12 carried", 1, true), "report printed")
  c.eq(fm:scriptTimers(), 0, "no timers left")
  c.eq(fm.env.invclean.scanner:isRunning(), false)

  local fm2 = fresh()
  fm2.responses = {}
  fm2:input("invclean")
  fm2:run()
  c.truthy(string.find(out(fm2), "scan failed", 1, true), "failed scan reported")
  c.eq(fm2:scriptTimers(), 0)
end)

T.test("stop, double start, help", function(c)
  local fm = fresh()
  fm:input("invclean")
  fm:input("invclean")
  c.truthy(string.find(out(fm), "a scan is already running", 1, true), "refused")
  fm:run(0.2)
  fm:input("invclean stop")
  fm:run()
  c.eq(fm.env.invclean.lastScan.status, "stopped")
  c.truthy(string.find(out(fm), "[invclean] stopped", 1, true), "stopped message")
  c.eq(#fm.sent, 1)
  fm:input("invclean stop")
  c.truthy(string.find(out(fm), "nothing to stop", 1, true), "nothing to stop")
  fm:input("invclean help")
  c.truthy(string.find(out(fm), "invclean debug on|off", 1, true), "help")
end)

T.test("settings file: keyWarnDays loaded, bad keys warned", function(c)
  local h = T.root .. "/build/test-home-config"
  os.execute('rm -rf "' .. h .. '" && mkdir -p "' .. h .. '/aard-invclean-data"')
  local f = assert(io.open(h .. "/aard-invclean-data/config.lua", "w"))
  f:write("return { keyWarnDays = 8, colour = 'red' }")
  f:close()
  local fm = fresh{ home = h }
  local text = out(fm)
  c.truthy(string.find(text, "unknown setting 'colour' ignored", 1, true), "warning")
  c.truthy(string.find(text, "settings loaded from", 1, true), "loaded")
  c.eq(fm.env.invclean.config.keyWarnDays, 8)
  fm:input("invclean")
  fm:run()
  c.truthy(string.find(out(fm), "a gate key lvl 5  expires soon", 1, true), "warning threshold used")
  fm.env.invclean.config.keyWarnDays = 3
end)
