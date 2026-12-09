-- The generated package script, run in tests/fakemudlet.lua.
local T = require("testlib")
local util = require("aard.util")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local seed = require("seed")
local world = require("world")

local ON = "You will now see inventory update tags."
local OFF = "You will no longer see inventory update tags."

local function fresh(name, opts)
  opts = opts or {}
  local home = T.root .. "/build/test-home-" .. name
  os.execute('rm -rf "' .. home .. '"')
  local responses = seed.responses()
  local inv = { state = opts.invmon or "off" }
  responses["invmon"] = function()
    inv.state = inv.state == "on" and "off" or "on"
    return (inv.state == "on" and ON or OFF) .. "\n\n" .. world.PROMPT
  end
  for k, v in pairs(opts.responses or {}) do responses[k] = v end
  local fm = fakemudlet.new{ home = home, responses = responses }
  for k, v in pairs(opts.globals or {}) do fm.env[k] = v end
  if opts.config then
    os.execute('mkdir -p "' .. home .. '/aard-scripts-data"')
    local f = io.open(home .. "/aard-scripts-data/config.lua", "w")
    f:write(opts.config)
    f:close()
  end
  fm:load(packager.script(T.root, "test"))
  return fm, inv, home
end

local function echoed(fm) return table.concat(fm.echoed) end
local function has(fm, s) return string.find(echoed(fm), s, 1, true) ~= nil end

T.test("install: one trigger, one alias, three handlers; help and status", function(c)
  local fm = fresh("install")
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 4, "aard, eqcheck, inveq (Session B), invclean (Session C)")
  c.eq(fm.count(fm.handlers), 4, "uninstall, level, disconnect, connect")
  c.eq(fm.env.aard._package, "aard-scripts")
  fm:input("aard help")
  c.truthy(has(fm, "aard status"), "help")
  fm:input("aard status")
  c.truthy(has(fm, "model: not scanned yet"), "status")
  c.truthy(has(fm, "invmon: unknown"), "invmon state")
  fm:input("aard bogus")
  c.truthy(has(fm, "unknown command 'bogus'"))
  c.eq(fm.sent, {})
end)

T.test("autoInvmon: the first prompt turns invmon on; the reply and its prompt are hidden", function(c)
  local fm, inv = fresh("auto")
  fm:line("Welcome back!")
  fm:run()
  c.eq(fm.sent, {})
  fm:line(world.PROMPT)
  fm:run()
  c.eq(fm.sent, { "invmon" })
  c.eq(inv.state, "on")
  c.eq(fm.env.aard.engine.toggle.state, "on")
  for _, s in ipairs(fm.screen) do
    if s.line == ON then c.eq(s.deleted, true, "reply hidden") end
  end
  fm:input("aard invmon status")
  c.truthy(has(fm, "invmon: on"))
end)

T.test("scan, tags hidden (alone and on a prompt line), events, verify, GMCP level", function(c)
  local fm = fresh("flow", { config = "return { autoInvmon = false }" })
  fm:input("aard scan")
  fm:run()
  c.truthy(has(fm, "scan done (5 reads): 15 carried (2 bags), 1 worn, 6 in bags, 1 keys"), echoed(fm))
  for _, s in ipairs(fm.screen) do
    if string.find(s.line, "^%d+,") then c.eq(s.deleted, true, "row hidden: " .. s.line) end
  end
  fm:line("{invmon}6,3887164451,3887193971,-1")
  c.eq(fm.screen[#fm.screen].deleted, true)
  fm:line("You put Academy Refresh Potion into Vladia's Shopping Bag.")
  c.eq(fm.screen[#fm.screen].deleted, false)
  fm:line(world.PROMPT .. "{invmon}5,3887164451,3887193971,-1")
  local last = fm.screen[#fm.screen]
  c.eq({ last.deleted, last.shown }, { false, world.PROMPT }, "the tag is cut, the prompt stays")
  fm:input("aard events")
  c.truthy(has(fm, "6 put into container"), "events listed")
  c.truthy(has(fm, "5 taken out of container"))
  fm:input("aard verify")
  fm:run()
  c.truthy(has(fm, "verify: no drift"), echoed(fm))
  local gg = fm.env.aard.api.gearGeneration()
  fm:gmcpStatus(30)
  c.eq(fm.env.aard.api.charLevel(), 30)
  c.eq(fm.env.aard.api.gearGeneration(), gg + 1)
  fm:input("aard status")
  c.truthy(has(fm, "character level 30"))
end)

T.test("invmon_01 and invmon_02 through the package: only tag lines are hidden", function(c)
  local fm = fresh("replay", { config = "return { autoInvmon = false }" })
  fm:input("aard scan")
  fm:run()
  local from = #fm.screen
  for _, name in ipairs({ "invmon_01_put_get_keep_wear.txt", "invmon_02_loot_pickup.txt" }) do
    for _, l in ipairs(util.toLines(T.fixture(name))) do fm:line(l) end
  end
  fm:run()
  for i = from + 1, #fm.screen do
    local s = fm.screen[i]
    local isTag = string.find(s.line, "^{inv") ~= nil
    c.eq(s.deleted, isTag, s.line)
  end
  c.eq(fm.env.aard.api.item(4002503233).name, "Jagged Bone Spear")
end)

T.test("debug on: tags stay on screen", function(c)
  local fm = fresh("debug", { config = "return { autoInvmon = false }" })
  fm:input("aard debug on")
  fm:line("{invmon}6,3887164451,3887193971,-1")
  c.eq(fm.screen[#fm.screen].deleted, false)
  fm:input("aard debug off")
  fm:line("{invmon}6,3887164451,3887193971,-1")
  c.eq(fm.screen[#fm.screen].deleted, true)
end)

T.test("aard-invclean present: invmon is not turned on automatically, one line explains", function(c)
  -- Session C: the one line is now the invclean coexistence line (the old
  -- invmon notice and invmonWithInvclean are gone); aard status says why.
  local fm = fresh("invclean", { globals = { invclean = { version = "0.5.0" } } })
  fm:line(world.PROMPT)
  fm:run()
  c.eq(fm.sent, {})
  c.truthy(has(fm, "aard-invclean is installed: uninstall it to use the built-in invclean"))
  c.eq(fm.env.aard.engine:status().invmonSkipped, "the old aard-invclean is installed")
  fm:input("aard invmon on")
  fm:run()
  c.eq(fm.sent, { "invmon" })
  c.truthy(has(fm, "invmon is on"))
end)

T.test("bad config: defaults plus one warning line per bad value", function(c)
  local fm = fresh("badcfg", { config = "return { timeout = 'x', modelMaxAgeSec = 5, foo = 1 }" })
  local text = echoed(fm)
  c.truthy(string.find(text, "'timeout' must be a number", 1, true))
  c.truthy(string.find(text, "'modelMaxAgeSec' = 5 is out of range", 1, true))
  c.truthy(string.find(text, "unknown setting 'foo'", 1, true))
  c.eq(fm.env.aard.config.timeout, 5)
end)

T.test("uninstall: invmon turned off, everything removed; reinstall works", function(c)
  local fm, inv = fresh("uninstall")
  fm:line(world.PROMPT)
  fm:run()
  c.eq(inv.state, "on")
  fm:input("aard scan")
  fm:run()
  fm:uninstall("aard-scripts")
  c.eq(fm.sent[#fm.sent], "invmon", "tags are turned off with the package")
  fm:run()
  c.eq(inv.state, "off")
  c.eq(fm.env.aard, nil)
  c.eq(fm.count(fm.triggers), 0)
  c.eq(fm.count(fm.aliases), 0)
  c.eq(fm.count(fm.handlers), 0)
  c.eq(fm:scriptTimers(), 0)
  c.eq(fm:input("aard status"), false, "the alias is gone")
  for name in pairs(fm.env.package.loaded) do
    c.truthy(string.sub(name, 1, 5) ~= "aard.", "module forgotten: " .. name)
  end
  fm:load(packager.script(T.root, "test"))
  c.eq(fm.count(fm.triggers), 1)
  fm:uninstall("aard-other")
  c.truthy(fm.env.aard ~= nil, "another package's uninstall is ignored")
end)

T.test("reload (script runs again): no duplicates, invmon not toggled by the reload itself", function(c)
  local fm = fresh("reload", { config = "return { autoInvmon = false }" })
  fm:load(packager.script(T.root, "test"))
  c.eq(fm.count(fm.triggers), 1)
  c.eq(fm.count(fm.aliases), 4)
  c.eq(fm.count(fm.handlers), 4)
  c.eq(fm.sent, {})
end)

T.test("a global 'aard' that is not ours is never overwritten", function(c)
  local mine = { something = true }
  local fm = fresh("foreign", { globals = { aard = mine } })
  c.eq(fm.env.aard, mine)
  c.eq(fm.count(fm.triggers), 0)
  c.truthy(has(fm, "aard-scripts NOT started"))
end)

T.test("disconnect: invmon state unknown, re-armed for the next prompt", function(c)
  local fm, inv = fresh("disconnect")
  fm:line(world.PROMPT)
  fm:run()
  fm:raise("sysDisconnectionEvent")
  c.eq(fm.env.aard.engine.toggle.state, "unknown")
  inv.state = "off"   -- whatever the game does on a new login
  fm:line(world.PROMPT)
  fm:run()
  c.eq(inv.state, "on")
end)
