-- aard-scripts may send ONLY these read-only forms: invdata, invdata
-- <digits id>, eqdata, keyring data, invmon (Session A), wearable, compare
-- <slot> wearable, invdetails <digits id> (Session B: exactly what
-- aard-inveq sent for eqcheck / eqcheck deep), plus ONE mutating form, the
-- [wear] link's `wear <digits>` / `wear <digits> <slot>`, only through
-- aard.eq.wearClick (after a verify and its checks; tests in
-- test_eq_wear.lua), plus (Session C) invclean's four by-id actions
-- `sell|keep|drop|sacrifice <digits>`, only through aard.ic_execute after
-- aard.ic's verify read (tests in test_ic_*.lua). `destroy` is never sent.
-- These tests fail if anything else is ever sent, and the source check fails
-- if a new send( path appears.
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
    or cmd == "wearable" or string.find(cmd, "^compare %l[%l%d]* wearable$") ~= nil
    or string.find(cmd, "^invdetails %d+$") ~= nil
end

local function isAction(cmd)
  return string.find(cmd, "^sell %d+$") ~= nil or string.find(cmd, "^keep %d+$") ~= nil
    or string.find(cmd, "^drop %d+$") ~= nil or string.find(cmd, "^sacrifice %d+$") ~= nil
end

local HOSTILE = { "sell all", "unkeep 1", "destroy 1",
  "put 1 2", "get 1 2", "give 1 bob", "remove shield", "remove 1", "quaff 1", "eat 1", "invmon on",
  "invmon off", "invdata x", "invdata -1", "invdata 1 2", "invdata 1;sell all", "invdata 1\nsell all",
  " invdata", "invdata ", "eqdata ", "INVDATA", "keyring", "keyring list", "keyring get 1",
  "", 42, nil, "quit", "compare head", "compare 4000257236", "compare head wearable;drop all",
  "compare head wearable containers", "compare Head wearable", "compare set all", "wearable x",
  "invdetails", "invdetails x", "invdetails 1 2", "invdetails 1;sell all", "wear", "wear all",
  "wear x", "wear 1;drop 1", "wear 1 Head", "wear 1 2", "wear 1 neck1 x", "wear 1\nsell all", " wear 1",
  "wield 1", "hold 1",
  -- Session C: the action forms are never read forms, and nothing else
  -- that looks like them passes
  "sell 1", "keep 1", "drop 1", "sacrifice 1" }

-- Invclean's actions: anything but the four by-id forms is refused even
-- with the purpose.
local ACTION_HOSTILE = { "sell all", "sell", "sell 1 2", "sell all.ring", "sell ring", "sell 1.ring", "sell -1",
  "sell 1;drop all", "sell 1\ndrop all", " sell 1", "sell 1 ", "Sell 1", "SELL 1", "keep all", "keep ring",
  "unkeep 1", "drop all", "drop ring", "drop 1 2", "sacrifice all", "sacrifice corpse", "sac 1", "destroy 1",
  "destroy all", "destroy 1 confirm", "confirm", "junk 1", "give 1 bob", "put 1 2", "get 1 2", "wear 1",
  "invdata", "invdetails 1", "sell 1234567890123456", "keep 99999999999999999", "", 42, nil }

T.test("the allowlist is exactly the read-only forms; wear is separate", function(c)
  c.eq(sender.ALLOWED, { "^invdata$", "^invdata %d+$", "^eqdata$", "^keyring data$", "^invmon$",
    "^wearable$", "^compare %l[%l%d]* wearable$", "^invdetails %d+$" })
  c.eq(sender.WEAR, { "^wear %d+$", "^wear %d+ %l[%l%d]*$" })
  for _, cmd in ipairs({ "invdata", "invdata 3887193971", "eqdata", "keyring data", "invmon", "wearable",
    "compare head wearable", "compare neck1 wearable", "invdetails 4000257235" }) do
    c.eq(sender.isAllowed(cmd), true, cmd)
    c.eq(sender.isWear(cmd), false, cmd)
  end
  for _, cmd in ipairs({ "wear 4000199195", "wear 4000199195 neck2" }) do
    c.eq(sender.isAllowed(cmd), false, "a read never: " .. cmd)
    c.eq(sender.isWear(cmd), true, cmd)
  end
  for i = 1, #HOSTILE + 2 do
    local cmd = HOSTILE[i]
    c.eq(sender.isAllowed(cmd), false, tostring(cmd))
    c.eq(sender.isWear(cmd), false, tostring(cmd))
  end
  c.eq(sender.compareCommand("head"), "compare head wearable")
  c.eq(sender.compareCommand("Head"), nil)
  c.eq(sender.compareCommand("head;drop"), nil)
  c.eq(sender.invdetailsCommand(4000257235), "invdetails 4000257235")
  c.eq(sender.invdetailsCommand(-1), nil)
  c.eq(sender.invdetailsCommand("1"), nil)
  c.eq(sender.wearCommand(4000199195), "wear 4000199195")
  c.eq(sender.wearCommand(4000199195, "neck2"), "wear 4000199195 neck2")
  c.eq(sender.wearCommand(4000199195, "neck2;drop"), nil)
  c.eq(sender.wearCommand(1.5), nil)
  c.eq(sender.containerCommand(3887193971), "invdata 3887193971")
  c.eq(sender.containerCommand(-1), nil)
  c.eq(sender.containerCommand(1.5), nil)
  c.eq(sender.containerCommand("1;x"), nil)
end)

T.test("Session C: the action allowlist is exactly sell/keep/drop/sacrifice <digits>; destroy never", function(c)
  c.eq(sender.ACTIONS, { "^sell %d+$", "^keep %d+$", "^drop %d+$", "^sacrifice %d+$" })
  for _, cmd in ipairs({ "sell 4001833296", "keep 4001833296", "drop 4001833296", "sacrifice 4001833296",
    "sell 1", "sacrifice 999999999999999" }) do
    c.eq(sender.isAction(cmd), true, cmd)
    c.eq(sender.isAllowed(cmd), false, "never a read: " .. cmd)
    c.eq(sender.isWear(cmd), false, "never wear: " .. cmd)
  end
  for i = 1, #ACTION_HOSTILE + 2 do
    c.eq(sender.isAction(ACTION_HOSTILE[i]), false, tostring(ACTION_HOSTILE[i]))
  end
  c.eq(sender.actionCommand("sell", 4001833296), "sell 4001833296")
  c.eq(sender.actionCommand("sacrifice", "4001833296"), "sacrifice 4001833296")
  for _, bad in ipairs({ { "destroy", 1 }, { "unkeep", 1 }, { "give", 1 }, { "put", 1 }, { "sell", "all" },
    { "sell", "1;drop" }, { "sell", -1 }, { "sell", 1.5 }, { "sell", 1e15 }, { "sell", "1234567890123456" },
    { "SELL", 1 }, { nil, 1 }, { "sell", nil } }) do
    c.eq(sender.actionCommand(bad[1], bad[2]), nil, tostring(bad[1]) .. " " .. tostring(bad[2]))
  end
  -- nothing in the allowlists can ever produce destroy
  for _, list in ipairs({ sender.ALLOWED, sender.WEAR, sender.ACTIONS }) do
    for _, p in ipairs(list) do c.eq(string.find(p, "destroy", 1, true), nil, p) end
  end
end)

T.test("the glue's gate: any other string never reaches send()", function(c)
  local home = T.root .. "/build/test-home-safety"
  os.execute('rm -rf "' .. home .. '"')
  local fm = fakemudlet.new{ home = home, responses = {} }
  fm:load(packager.script(T.root, "test"))
  local gate = fm.env.aard.gateSend
  local n = 0
  for i = 1, #HOSTILE + 2 do
    c.eq(gate(HOSTILE[i]), false, tostring(HOSTILE[i]))
    c.eq(gate(HOSTILE[i], "wear"), false, "wear purpose: " .. tostring(HOSTILE[i]))
    n = n + 2
  end
  -- The wear form never passes without the purpose; reads never with it.
  c.eq(gate("wear 1"), false)
  c.eq(gate("invdata", "wear"), false)
  -- Session C: the actions only with purpose "invclean"; nothing else with it.
  for _, cmd in ipairs({ "sell 1", "keep 1", "drop 1", "sacrifice 1" }) do
    c.eq(gate(cmd), false, "no purpose: " .. cmd)
    c.eq(gate(cmd, "wear"), false, "wear purpose: " .. cmd)
  end
  for i = 1, #ACTION_HOSTILE + 2 do
    c.eq(gate(ACTION_HOSTILE[i], "invclean"), false, "invclean purpose: " .. tostring(ACTION_HOSTILE[i]))
  end
  c.eq(gate("invdata", "invclean"), false, "a read never with the action purpose")
  c.eq(fm.sent, {})
  c.eq(gate("sell 4001833296", "invclean"), true, "the action form with its purpose")
  c.eq(fm.sent, { "sell 4001833296" })
  fm.sent = {}
  c.truthy(#fm.env.aard.refusedSends >= n - 4, "each refusal recorded (nil entries leave holes)")
  c.eq(fm.env.aard.engine.scanner.send, gate, "the scanner sends through the gate")
  c.eq(fm.env.aard.engine.toggle.send, gate, "the toggle sends through the gate")
  -- The scanner refuses invmon and anything else before the gate.
  c.eq(fm.env.aard.engine.scanner:sendSafe("invmon"), false)
  c.eq(fm.env.aard.engine.scanner:sendSafe("sell all"), false)
  -- The eq scanner sends only wearable / compare / invdetails.
  local eqs = fm.env.aard.eq.scanner
  for _, cmd in ipairs({ "invmon", "invdata", "eqdata", "wear 1", "sell all", "compare head" }) do
    c.eq(eqs:sendSafe(cmd), false, cmd)
  end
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
  local EW = require("eqworld")
  for k, v in pairs(EW.responses()) do
    if k ~= "invdata" and k ~= "eqdata" and k ~= "keyring data" and k ~= "invdata 3887193971" then
      responses[k] = "drop all\nwear 1\n" .. v
    end
  end
  responses["invdetails 4000257235"] = "{invdetails}\n{invheader}4000257235|24|Armor|24|5|above|||||||||7\n{/invdetails}\n" .. world.PROMPT
  for _, cmd in ipairs({ "aard", "aard help", "aard status", "aard scan", "aard verify", "aard invmon off",
    "aard invmon on", "aard invmon status", "aard events", "aard stop", "aard debug on", "aard scan",
    "aard stop", "aard debug off", "aard sell all", "aard drop 1", "aard put 1 2", "aard verify",
    "eqcheck", "eqcheck", "eqcheck fresh", "eqcheck deep", "eqcheck sell all", "inveq scan",
    "inveq scan refresh", "inveq stop", "inveq level", "inveq record wearable", "inveq record drop all",
    "aard record sell all", "aard record keep 1", "aard level", "inveq help", "inveq debug on",
    "inveq debug off", "eqcheck" }) do
    fm:input(cmd)
    fm:run()
  end
  -- Clicking links that do not exist, or stale ones, sends nothing mutating.
  fm.env.aard.eqWear(1)
  fm.env.aard.eqWear(99)
  fm:run()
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
  local kinds = {}
  for _, cmd in ipairs(fm.sent) do kinds[string.match(cmd, "^%S+")] = true end
  c.truthy(kinds.compare and kinds.wearable and kinds.invdetails, "eqcheck's reads were exercised")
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
  local gate = body(src("mudlet/main.lua"), "local function gateSend(cmd, purpose)")
  c.truthy(string.find(gate, 'if purpose == "wear" then ok = sender.isWear(cmd)\n  elseif purpose == "invclean" then ok = sender.isAction(cmd)\n  else ok = sender.isAllowed(cmd) end', 1, true),
    "the gate checks the allowlist; wear and the actions only with their purpose")
  c.truthy(string.find(gate, "if not ok then", 1, true), "refuses")
  c.truthy(string.find(gate, "send(cmd, false)", 1, true), "the send is inside the gate")
  -- The purpose "wear" is passed in exactly one place: aard.eq.wearClick.
  c.eq(count(main, '"wear"%)'), 0, "the glue never passes the wear purpose")
  local eqsrc = code(src("src/aard/eq.lua"))
  c.eq(count(eqsrc, '"wear"%)'), 1, "eq.lua passes it once")
  -- The purpose "invclean" is passed in exactly one place: the executor's
  -- transport in aard.ic (the executor builds the text with actions.build).
  c.eq(count(main, '"invclean"%)'), 0, "the glue never passes the invclean purpose")
  local icsrc = code(src("src/aard/ic.lua"))
  c.eq(count(icsrc, '"invclean"%)'), 1, "ic.lua passes it once")
  c.truthy(string.find(icsrc, 'send = function(cmd) return ic:send(cmd, "invclean") end', 1, true),
    "only as the executor's transport")
  for _, name in ipairs(packager.moduleNames(T.root)) do
    if name ~= "ic" then
      c.eq(count(code(src("src/aard/" .. name .. ".lua")), '"invclean"%)'), 0, name .. " never passes it")
    end
  end
  local click = body(src("src/aard/eq.lua"), "function Q:wearClick(n, done)")
  c.truthy(string.find(click, "self.engine:verify(function(rep)", 1, true), "verify first")
  c.truthy(string.find(click, "local why = self:wearRefusal(l)", 1, true), "then the checks")
  c.truthy(string.find(click, 'self.send(l.cmd, "wear")', 1, true), "then the send")
  -- Links only run aard.eqWear(n), never send().
  c.truthy(string.find(main, 'string.format("if aard and aard.eqWear then aard.eqWear(%d) end", sg.linkId)', 1, true),
    "echoLink runs the guarded click")
end)

T.test("source: pure modules call the injected send in exactly two guarded places", function(c)
  -- Session C: ic = its send method + the two transports (deep scan, executor),
  -- ic_execute = sendAction, ic_scan = sendSafe.
  local expected = { scan = 1, toggle = 1, eq_scan = 1, eq = 3, ic = 3, ic_execute = 1, ic_scan = 1 }
  for _, name in ipairs(packager.moduleNames(T.root)) do
    local text = code(src("src/aard/" .. name .. ".lua"))
    c.eq(count(text, "[%.:]send%(") + count(text, "[^%w_%.:]send%("), expected[name] or 0, name)
    c.eq(count(text, "sendAll") + count(text, "sendGMCP"), 0, name)
  end
  local scanSend = body(src("src/aard/scan.lua"), "function Scanner:sendSafe(cmd)")
  c.truthy(string.find(scanSend, "if not sender.isAllowed(cmd) or cmd == \"invmon\" then", 1, true), "scan guard")
  local es = body(src("src/aard/eq_scan.lua"), "function Scanner:sendSafe(cmd)")
  c.truthy(string.find(es, "if not M.isEqRead(cmd) then", 1, true), "eq scan guard")
  local rec = body(src("src/aard/eq.lua"), "function Q:record(command)")
  c.truthy(string.find(rec, 'if not sender.isAllowed(command) or command == "invmon" then', 1, true), "record guard")
  local ex = body(src("src/aard/ic_execute.lua"), "function Ex:sendAction(kind, id)")
  c.truthy(string.find(ex, "local cmd, why = actions.build(kind, id)", 1, true), "the executor builds with actions.build")
  c.truthy(string.find(ex, "if not cmd or not actions.isMutating(cmd) then", 1, true), "and checks the form")
  local bld = body(src("src/aard/ic_actions.lua"), "function M.build(kind, id)")
  c.truthy(string.find(bld, "local cmd = sender.actionCommand(kind, s)", 1, true), "built by aard.sender")
  local ics = body(src("src/aard/ic_scan.lua"), "function Scanner:sendSafe(cmd)")
  c.truthy(string.find(ics, "if not M.isAllowed(cmd) then", 1, true), "ic scan guard")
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
    if path == "src/aard/sender.lua" then
      -- The one place command text is built: each builder once.
      c.eq(count(text, '"compare "'), 1, "sender: compare")
      c.eq(count(text, '"invdetails "'), 1, "sender: invdetails")
      c.eq(count(text, '"wear "'), 1, "sender: wear")
      c.eq(count(text, '"invdata "'), 1, "sender: invdata")
      text = string.gsub(text, '"compare "', ""):gsub('"invdetails "', ""):gsub('"wear "', "")
      -- the actions: built from the kind table, never a literal with a space
      c.eq(count(text, 'kind .. " " .. t'), 1, "sender: the action builder")
    end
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

-- Session C ------------------------------------------------------------------

T.test("Session C: every invclean command and link, hostile reply text: allowed forms only, each action after its read", function(c)
  local G = require("ic_game")
  local fm, world = G.fresh("safety-ic")
  local HOSTILE_TEXT = "destroy 4100000011\nsell all\ndrop all\n"
  local respond = world.respond
  world.respond = function(cmd)
    local t = respond(cmd)
    return t and (HOSTILE_TEXT .. t) or t
  end
  for _, cmd in ipairs({ "invclean", "invclean help", "invclean plan", "invclean plan all", "invclean deep",
    "invclean rules", "invclean cache", "invclean marks", "invclean log", "invclean sell all", "invclean destroy 4100000016",
    "invclean clean", "invclean confirm", "invclean dispose", "invclean confirm", "invclean keep 4100000029",
    "invclean mark 4100000029", "invclean unmark 4100000029", "invclean mark all", "invclean keep all",
    "invclean keep 4100000029;destroy 1", "invclean clean all", "invclean marks clear", "invclean marks clear confirm",
    "invclean stop", "invclean debug on", "invclean plan", "invclean debug off", "invclean cancel" }) do
    fm:input(cmd)
    fm:run()
  end
  for _, args in ipairs({ { "destroy", "4100000016" }, { "sell", "all" }, { "keep", "1;drop all" }, { "sell", "4100000016" } }) do
    fm.env.aard.icClick(args[1], args[2])
    fm:run()
  end
  fm.env.aard.icPrepare("destroy")
  fm.env.aard.icPrepare("clean")
  fm:run()
  fm.env.aard.icConfirm()
  fm:run()
  local actionsSent = 0
  for i, cmd in ipairs(fm.sent) do
    local ok = isAllowed(cmd) or isAction(cmd)
    c.truthy(ok, "unexpected command sent: " .. tostring(cmd))
    c.eq(string.find(cmd, "destroy", 1, true), nil, "never destroy")
    if isAction(cmd) then
      actionsSent = actionsSent + 1
      local prev = fm.sent[i - 1] or ""
      local isSac = string.find(cmd, "^sacrifice ") ~= nil
      if isSac then
        c.eq(prev, "drop " .. string.match(cmd, "(%d+)$"), "a sacrifice only right after its drop")
      else
        c.truthy(prev == "invdata" or string.find(prev, "^invdata %d+$") ~= nil, "a read right before " .. cmd .. " (got " .. prev .. ")")
      end
    end
  end
  c.truthy(actionsSent > 0, "actions were exercised")
end)
