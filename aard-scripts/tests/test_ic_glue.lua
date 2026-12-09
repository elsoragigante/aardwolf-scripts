-- Ported from aard-invclean 0.5.0 (tests/test_glue.lua), Session C: the
-- generated package script (now aard-scripts) against tests/fakemudlet.lua:
-- install, uninstall, and `invclean` (the report) on fixture 01.
-- Setup changes: tests/icglue.lua; the inventory comes from aard's model,
-- seeded by the engine's scan (invdata, eqdata, keyring data, invdata <bag>).
-- Changed expectations are marked "Session C" with the reason.
local T = require("testlib")
local IG = require("icglue")

local PROMPT = IG.PROMPT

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

local function fresh(name, opts)
  opts = opts or {}
  local r = opts.responses or responses()
  opts.respond = function(cmd) return r[cmd] end
  opts.invmon = opts.invmon or "silent"   -- the old package never toggled invmon
  local fm, h = IG.fresh(name, opts)
  fm.r = r
  return fm, h
end

local function out(fm) return table.concat(fm.echoed) end

T.test("install creates one trigger, one alias, one event handler", function(c)
  local fm = fresh("install", { settle = false })
  c.eq(fm.count(fm.triggers), 1)
  -- Session C: one package: aard, eqcheck, inveq and invclean; aard's handlers
  c.eq(fm.count(fm.aliases), 4)
  c.eq(fm.count(fm.handlers), 4)
  c.eq(fm.handlers["aard/uninstall"].event, "sysUninstallPackage")
  c.eq(fm.env.aard.version, "test")
  c.truthy(fm.env.aard.ic ~= nil, "the invclean module")
  c.eq(rawget(fm.env, "invclean"), nil, "no global of that name")
  c.eq(fm.sent, {}, "nothing sent at install")
end)

T.test("running the script again leaves no duplicates", function(c)
  local fm = fresh("reload", { settle = false })
  fm:load(IG.script())
  fm:load(IG.script())
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 4)
  c.eq(fm.count(fm.handlers), 4)
end)

T.test("uninstall mid-scan removes triggers, aliases, timers, handlers and the global", function(c)
  local fm = fresh("uninstall")
  fm:input("invclean")
  fm:run(fm.now + 0.2)
  c.truthy(fm:scriptTimers() > 0, "timers pending mid-scan")
  fm:uninstall("aard-inveq")
  c.truthy(fm.env.aard ~= nil, "another package's uninstall is ignored")
  fm:uninstall("aard-scripts")
  c.eq(fm.count(fm.triggers), 0)
  c.eq(fm.count(fm.aliases), 0)
  c.eq(fm.count(fm.handlers), 0)
  c.eq(fm:scriptTimers(), 0)
  c.eq(rawget(fm.env, "aard"), nil)
  local left = {}
  for name in pairs(fm.env.package.loaded) do left[#left + 1] = name end
  for name in pairs(fm.env.package.preload) do left[#left + 1] = name end
  c.eq(left, {})
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n, "nothing sent after uninstall")
  fm:load(IG.script())
  c.eq(fm.count(fm.triggers), 1, "reinstall works")
end)

T.test("replay of fixture 01: report data model and printed report", function(c)
  local fm = fresh("replay")
  fm:input("invclean")
  fm:run()
  -- Session C: the model's seeding scan reads the worn items too
  c.eq(fm.sent, { "invdata", "eqdata", "keyring data", "invdata 3887193971" })
  local ic = fm.env.aard.ic
  c.eq(ic.lastScan.status, "ok")
  local m = ic.lastModel
  c.eq(m.totals, { carried = 12, kept = 2, unkept = 10, inContainers = 6, keys = 6 })
  local groups = {}
  for _, g in ipairs(m.groups) do groups[#groups + 1] = g.typeName .. " " .. g.count end
  c.eq(groups, { "Treasure 2", "Potion 6", "Container 1", "Food 2", "Boat 1" })
  c.eq(m.groups[3].entries[1].contents.count, 6)
  c.eq(m.keys[1].name, "a gate key")
  -- Session C: the time left is counted from the model's expiry, at the
  -- moment of the report (the scan read it ~1 s earlier in virtual time).
  c.truthy(math.abs(m.keys[6].timer - 1194239) <= 2, "timer " .. tostring(m.keys[6].timer))
  local text = out(fm)
  c.truthy(string.find(text, "[invclean] reading inventory, keyring and containers", 1, true), "start")
  c.truthy(string.find(text, "Potion (6)\n", 1, true), "group header")
  c.truthy(string.find(text, "  Academy Healing Potion x2 [H]\n", 1, true), "merged entry")
  c.truthy(string.find(text, "Totals: 12 carried, 2 kept, 10 unkept, 6 in containers, 6 keys", 1, true), "footer")
  c.truthy(not string.find(text, "{invdata", 1, true), "no raw tags in the report")
  c.eq(fm.lostEcho, nil, "no output echoed onto a deleted line")
  c.truthy(#fm.colors > 0, "colored output")
  -- Session C: a second report reads only what is not fresh (invmon is off
  -- here): within eqFreshSec nothing at all.
  fm.sent = {}
  fm:input("invclean")
  fm:run()
  c.eq(fm.sent, {}, "the model was just read")
end)

T.test("replay: captured lines and bare prompts hidden, other text kept", function(c)
  local fm = fresh("screen")
  fm:line("You say 'hi'")
  c.eq(fm.screen[#fm.screen].deleted, false, "nothing pending")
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
  -- it stays whole. Session C: in the keyring reply the whole line goes
  -- during our read (aard-scripts 0.1.1), where aard-invclean cut the tag
  -- and left the prompt.
  local tagLine = PROMPT .. "{keyring}"
  c.eq(seen[tagLine][1].shown, tagLine)
  c.eq(seen[tagLine][2].deleted, true)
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
  local fm = fresh("idle")
  local n = #fm.screen
  fm:line(PROMPT)
  fm:line(PROMPT .. "{keyring}")
  fm:line("{invdata}")
  for i = n + 1, #fm.screen do
    local s = fm.screen[i]
    c.eq(s.deleted, false)
    c.eq(s.shown, s.line)
  end
end)

T.test("debug on: nothing hidden, sends and captures echoed", function(c)
  local fm = fresh("debug")
  local deleted = fm.deleted
  fm:input("invclean debug on")
  fm:input("invclean")
  fm:run()
  c.eq(fm.deleted, deleted)
  c.eq(fm.edits, nil)
  local text = out(fm)
  -- Session C: the reads are the engine's; its debug lines say what was sent
  c.truthy(string.find(text, "[aard] debug: sent: invdata\n", 1, true), "sent")
  c.truthy(string.find(text, "[aard] debug: sent: keyring data\n", 1, true), "sent keyring")
  c.truthy(string.find(text, "[aard] debug: sent: invdata 3887193971\n", 1, true), "sent bag")
  fm:input("invclean debug off")
  c.eq(fm.env.aard.ic.debug, false)
end)

T.test("timeouts end cleanly with a report", function(c)
  -- Session C: changed. The model's seeding scan is all or nothing: a
  -- keyring or bag timeout fails it (the model is left as it was), where
  -- aard-invclean printed a report with the error. No timers are left.
  local fm = fresh("timeouts")
  fm.r["keyring data"] = nil
  fm.r["invdata 3887193971"] = nil
  fm:input("invclean")
  fm:run()
  local text = out(fm)
  c.truthy(string.find(text, "scan failed: failed: keyring data: timeout", 1, true), text)
  c.eq(fm:scriptTimers(), 0, "no timers left")
  c.eq(fm.env.aard.ic.modelWait, nil)
  -- With the keyring answering, a bag timeout fails it too.
  local fm1 = fresh("timeouts1")
  fm1.r["invdata 3887193971"] = nil
  fm1:input("invclean")
  fm1:run()
  c.truthy(string.find(out(fm1), "scan failed: failed: invdata 3887193971: timeout", 1, true), out(fm1))

  local fm2 = fresh("timeouts2")
  for k in pairs(fm2.r) do fm2.r[k] = nil end
  fm2:input("invclean")
  fm2:run()
  c.truthy(string.find(out(fm2), "scan failed", 1, true), "failed scan reported")
  c.eq(fm2:scriptTimers(), 0)
end)

T.test("stop, double start, help", function(c)
  local fm = fresh("stop")
  fm:input("invclean")
  fm:input("invclean")
  c.truthy(string.find(out(fm), "a scan is already running", 1, true), "refused")
  fm:run(fm.now + 0.2)
  fm:input("invclean stop")
  fm:run()
  c.eq(fm.env.aard.ic.lastScan, nil, "Session C: no report from a stopped read")
  c.truthy(string.find(out(fm), "[invclean] stopped", 1, true), "stopped message")
  c.eq(#fm.sent, 1)
  fm:input("invclean stop")
  c.truthy(string.find(out(fm), "nothing to stop", 1, true), "nothing to stop")
  fm:input("invclean help")
  c.truthy(string.find(out(fm), "debug on|off", 1, true), "help")
end)

T.test("settings file: keyWarnDays loaded, bad keys warned", function(c)
  -- Session C: the settings file is aard-scripts-data/config.lua
  local fm = fresh("config", { config = "return { keyWarnDays = 8, colour = 'red' }" })
  local text = out(fm)
  c.truthy(string.find(text, "unknown setting 'colour' ignored", 1, true), "warning")
  c.truthy(string.find(text, "settings loaded from", 1, true), "loaded")
  c.eq(fm.env.aard.config.keyWarnDays, 8)
  fm:input("invclean")
  fm:run()
  c.truthy(string.find(out(fm), "a gate key lvl 5  expires soon", 1, true), "warning threshold used")
end)
