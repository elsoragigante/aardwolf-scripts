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

T.test("install creates one trigger, one alias, one uninstall handler", function(c)
  local fm = fresh()
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 1)
  c.eq(fm.count(fm.handlers), 1)
  c.eq(fm.env.inveq.version, "test")
end)

T.test("running the script again leaves no duplicates", function(c)
  local fm = fresh()
  fm:load(script)
  fm:load(script)
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 1)
  c.eq(fm.count(fm.handlers), 1)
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

T.test("inveq scan: summary printed, captured lines hidden, prompts kept", function(c)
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
  local deletedPrompts, deletedData = 0, 0
  for _, s in ipairs(fm.screen) do
    if string.find(s.line, "%[%d+/%d+hp") and s.deleted then deletedPrompts = deletedPrompts + 1 end
    if s.line == "{eqdata}" and s.deleted then deletedData = deletedData + 1 end
  end
  c.eq(deletedPrompts, 0)
  c.eq(deletedData, 1)
  c.eq(fm.env.inveq.lastScan.status, "ok")
  c.eq(fm.lostEcho, nil, "no output echoed onto a deleted line")
end)

T.test("debug on: nothing is deleted", function(c)
  local fm = fresh()
  fm:input("inveq debug on")
  fm:input("inveq scan")
  fm:run()
  c.eq(fm.deleted, 0)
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
  c.eq(fm.deleted, 0, "recording hides nothing")
  c.eq(fm:scriptTimers(), 0, "record timer killed")
end)

T.test("help and unknown commands print the help", function(c)
  local fm = fresh()
  fm:input("inveq")
  c.truthy(string.find(table.concat(fm.echoed), "inveq record <cmd>", 1, true), "help")
end)
