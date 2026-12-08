-- Session A may send ONLY: invdata, invdata <digits id>, eqdata,
-- keyring data, invmon. These tests fail if anything else is ever sent, and
-- the source check fails if a new send( path appears.
local T = require("testlib")
local util = require("aard.util")
local sender = require("aard.sender")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local seed = require("seed")
local world = require("world")

-- Written out independently of aard.sender on purpose.
local function isAllowed(cmd)
  return cmd == "invdata" or cmd == "eqdata" or cmd == "keyring data" or cmd == "invmon"
    or string.find(cmd, "^invdata %d+$") ~= nil
end

T.test("the allowlist is exactly the five forms", function(c)
  c.eq(sender.ALLOWED, { "^invdata$", "^invdata %d+$", "^eqdata$", "^keyring data$", "^invmon$" })
  for _, cmd in ipairs({ "invdata", "invdata 3887193971", "eqdata", "keyring data", "invmon" }) do
    c.eq(sender.isAllowed(cmd), true, cmd)
  end
  for _, cmd in ipairs({ "sell all", "sell 1", "keep 1", "unkeep 1", "drop 1", "sacrifice 1", "destroy 1",
    "put 1 2", "get 1 2", "give 1 bob", "wear 1", "remove shield", "quaff 1", "eat 1", "invmon on",
    "invmon off", "invdata x", "invdata -1", "invdata 1 2", "invdata 1;sell all", "invdata 1\nsell all",
    " invdata", "invdata ", "eqdata ", "INVDATA", "keyring", "keyring list", "keyring get 1",
    "invdetails 1", "", 42, nil, "quit" }) do
    c.eq(sender.isAllowed(cmd), false, tostring(cmd))
  end
  c.eq(sender.containerCommand(3887193971), "invdata 3887193971")
  c.eq(sender.containerCommand(-1), nil)
  c.eq(sender.containerCommand(1.5), nil)
  c.eq(sender.containerCommand("1;x"), nil)
end)

T.test("the glue's gate: any other string never reaches send()", function(c)
  local home = T.root .. "/build/test-home-safety"
  os.execute('rm -rf "' .. home .. '"')
  local fm = fakemudlet.new{ home = home, responses = {} }
  fm:load(packager.script(T.root, "test"))
  local gate = fm.env.aard.gateSend
  local hostile = { "sell all", "drop 1", "put 1 2", "keep 1", "invmon on", "invdata; sell all",
    "invdata 1\nsell all", "", "quit", "wear 1" }
  for _, cmd in ipairs(hostile) do c.eq(gate(cmd), false, cmd) end
  c.eq(fm.sent, {})
  c.eq(#fm.env.aard.refusedSends, #hostile)
  c.eq(fm.env.aard.engine.scanner.send, gate, "the scanner sends through the gate")
  c.eq(fm.env.aard.engine.toggle.send, gate, "the toggle sends through the gate")
  -- The scanner refuses invmon and anything else before the gate.
  c.eq(fm.env.aard.engine.scanner:sendSafe("invmon"), false)
  c.eq(fm.env.aard.engine.scanner:sendSafe("sell all"), false)
  c.eq(fm.sent, {})
end)

T.test("every command, every fixture replayed, hostile reply text: only the five forms are sent", function(c)
  local home = T.root .. "/build/test-home-safety2"
  os.execute('rm -rf "' .. home .. '"')
  local responses = seed.responses()
  local state = "off"
  responses["invmon"] = function()
    state = state == "on" and "off" or "on"
    return "sell all\n" .. (state == "on" and "You will now see inventory update tags."
      or "You will no longer see inventory update tags.") .. "\n" .. world.PROMPT
  end
  responses["invdata"] = "drop all\n" .. responses["invdata"]
  local fm = fakemudlet.new{ home = home, responses = responses }
  fm:load(packager.script(T.root, "test"))
  fm:line(world.PROMPT)
  fm:run()
  for _, cmd in ipairs({ "aard", "aard help", "aard status", "aard scan", "aard verify", "aard invmon off",
    "aard invmon on", "aard invmon status", "aard events", "aard stop", "aard debug on", "aard scan",
    "aard stop", "aard debug off", "aard sell all", "aard drop 1", "aard put 1 2", "aard verify" }) do
    fm:input(cmd)
    fm:run()
  end
  for _, name in ipairs({ "invmon_01_put_get_keep_wear.txt", "invmon_02_loot_pickup.txt",
    "container_01_keep_survives_put_get.txt" }) do
    for _, l in ipairs(util.toLines(T.fixture(name))) do fm:line(l) end
    fm:run()
  end
  -- Events for unknown ids trigger refreshes.
  fm:line("{invmon}6,777,3887193971,-1")
  fm:line("{invmon}2,778,-1,5")
  fm:line("{invmon}4,779,-1,-1")
  fm:run()
  local api = fm.env.aard.api
  api.verify(function() end)
  api.ensure(function() end)
  fm:run()
  fm:uninstall("aard-scripts")
  fm:run()
  c.truthy(#fm.sent > 10, "plenty was sent")
  for _, cmd in ipairs(fm.sent) do c.truthy(isAllowed(cmd), "unexpected command sent: " .. tostring(cmd)) end
end)

-- Source check ---------------------------------------------------------------
local function src(path) return packager.readFile(T.root .. "/" .. path) end
local function count(text, pattern)
  local n = 0
  for _ in string.gmatch(text, pattern) do n = n + 1 end
  return n
end
local function body(text, header)
  local s = assert(string.find(text, header, 1, true), header)
  local e = assert(string.find(text, "\nend\n", s, true), header .. " end")
  return string.sub(text, s, e)
end
local function code(text) return (string.gsub(text, "%-%-[^\n]*", "")) end

T.test("source: one send() in the glue, inside the guarded gate", function(c)
  local main = code(src("mudlet/main.lua"))
  c.eq(count(main, "[^%w_%.:]send%("), 1, "main.lua send(")
  c.eq(count(main, "sendAll"), 0)
  c.eq(count(main, "sendGMCP"), 0)
  c.eq(count(main, "sendTelnet"), 0)
  local gate = body(src("mudlet/main.lua"), "local function gateSend(cmd)")
  c.truthy(string.find(gate, "if not sender.isAllowed(cmd) then", 1, true), "the gate checks the allowlist")
  c.truthy(string.find(gate, "send(cmd, false)", 1, true), "the send is inside the gate")
end)

T.test("source: pure modules call the injected send in exactly two guarded places", function(c)
  local expected = { scan = 1, toggle = 1 }
  for _, name in ipairs(packager.moduleNames(T.root)) do
    local text = code(src("src/aard/" .. name .. ".lua"))
    c.eq(count(text, "[%.:]send%(") + count(text, "[^%w_%.:]send%("), expected[name] or 0, name)
    c.eq(count(text, "sendAll") + count(text, "sendGMCP"), 0, name)
  end
  local scanSend = body(src("src/aard/scan.lua"), "function Scanner:sendSafe(cmd)")
  c.truthy(string.find(scanSend, "if not sender.isAllowed(cmd) or cmd == \"invmon\" then", 1, true), "scan guard")
  local tg = code(src("src/aard/toggle.lua"))
  c.truthy(string.find(tg, 'self.send("invmon")', 1, true), "the toggle sends only the literal invmon")
end)

-- Labels such as "wear" (a change type) or "put into container" (an event
-- description) are allowed; command text is not.
T.test("source: no mutating command text anywhere", function(c)
  local files = { "mudlet/main.lua" }
  for _, name in ipairs(packager.moduleNames(T.root)) do files[#files + 1] = "src/aard/" .. name .. ".lua" end
  for _, path in ipairs(files) do
    local text = code(src(path))
    for _, word in ipairs({ "sell", "keep", "unkeep", "drop", "sacrifice", "sac", "destroy", "get", "put",
      "give", "wear", "remove", "quaff", "eat", "junk", "confirm", "invdetails" }) do
      -- A command being built: the word then a space and a closing quote
      -- (joined to an id), "all", an id or a format.
      for _, q in ipairs({ '"', "'" }) do
        for _, tail in ipairs({ " " .. q, " all", " %%", " %d" }) do
          c.eq(count(text, q .. word .. tail), 0, path .. ": " .. q .. word .. tail)
        end
      end
    end
  end
end)
