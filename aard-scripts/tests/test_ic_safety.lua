-- Ported from aard-invclean 0.5.0 (tests/test_safety.lua), Session C.
-- Nothing but the eight forms aard-invclean sent may be sent by invclean:
--   read-only : invdata, invdata <id>, keyring data, invdetails <id>
--   mutating  : sell <id>, keep <id>, drop <id>, sacrifice <id>  (Session 3)
-- plus what aard-scripts already sends for its model (Session C setup
-- change: eqdata in the seeding scan, invmon the toggle, and eqcheck's
-- reads wearable / compare <slot> wearable when the built-in eqcheck answers
-- the GEAR-CANDIDATE question). `destroy` and `wear` never come from
-- invclean. The deep scanner may send only the read-only four. The source
-- checks are ported onto aard-scripts' files (aard's own in test_safety.lua).
local T = require("testlib")
local scan = require("aard.ic_scan")
local packager = require("packager")
local IG = require("icglue")

local PROMPT = IG.PROMPT

-- Written out independently of aard.sender / aard.ic_actions on purpose.
local function isModelRead(cmd)
  return cmd == "eqdata" or cmd == "invmon" or cmd == "wearable"
    or string.find(cmd, "^compare %l[%l%d]* wearable$") ~= nil
end

local function isOneOfEight(cmd)
  if cmd == "invdata" or cmd == "keyring data" or isModelRead(cmd) then return true end
  for _, p in ipairs({ "^invdata %d+$", "^invdetails %d+$", "^sell %d+$", "^keep %d+$",
    "^drop %d+$", "^sacrifice %d+$" }) do
    if string.find(cmd, p) then return true end
  end
  return false
end

local function isReadOnly(cmd)
  return cmd == "invdata" or cmd == "keyring data" or string.find(cmd, "^invdata %d+$") ~= nil
    or string.find(cmd, "^invdetails %d+$") ~= nil or isModelRead(cmd)
end

local function allowedOnly(c, sent, label, readOnly)
  c.truthy(#sent > 0, label .. ": something was sent")
  for _, cmd in ipairs(sent) do
    local ok = readOnly and isReadOnly(cmd) or (not readOnly and isOneOfEight(cmd))
    c.truthy(ok, label .. ": unexpected command sent: " .. tostring(cmd))
  end
end

T.test("scan: the four read commands; nothing else", function(c)
  c.eq(scan.ALLOWED, { "^invdata$", "^invdata %d+$", "^keyring data$", "^invdetails %d+$" })
  for _, cmd in ipairs({ "invdata", "invdata 3887193971", "keyring data", "invdetails 4001833296" }) do
    c.eq(scan.isAllowed(cmd), true, cmd)
  end
  for _, cmd in ipairs({ "sell all", "sell boots", "drop boots", "sacrifice boots", "sac boots",
    "destroy boots", "keep bag", "unkeep bag", "get all bag", "put all bag", "give x bob",
    "junk boots", "invdata; sell all", "invdata\nsell all", "invdata 1 sell", "keyring get key",
    "keyring data x", " invdata", "invdata ", "eqdata", "", nil, 42,
    "invdetails", "invdetails ", "invdetails x", "invdetails 1;sell all", "invdetails 1\nsell all",
    "invdetails 1 2", "invdetails -1", "invdetails boots", "sell 4001833296", "drop 4001833296" }) do
    c.eq(scan.isAllowed(cmd), false, tostring(cmd))
  end
end)

T.test("sendSafe refuses anything else and never calls send", function(c)
  local sent = {}
  local s = scan.new{ send = function(cmd) sent[#sent + 1] = cmd end, timer = function() end }
  c.eq(s:sendSafe("sell all"), false)
  c.eq(s:sendSafe("drop boots"), false)
  c.eq(s:sendSafe("keyring data"), true)
  c.eq(sent, { "keyring data" })
  c.eq(s.refused, { "sell all", "drop boots" })
end)

T.test("a full scan (with stray mutating text in the replies) sends only read commands", function(c)
  -- Session C setup: the model's seeding scan through the package (`invclean`)
  local r = {
    ["invdata"] = T.fixture("06_keep_sell_session.txt") .. "\n" .. T.fixture("07_unkept_and_boots_refusal.txt"),
    ["keyring data"] = T.fixture("01_batch_listing.txt"),
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt"),
  }
  local fm = IG.fresh("safety-scan", { respond = function(cmd) return r[cmd] end, invmon = "silent" })
  fm:input("invclean")
  fm:run()
  local result = fm.env.aard.ic.lastScan
  c.eq(result.status, "ok")
  c.eq(#result.inventory, 13)
  allowedOnly(c, fm.sent, "scanner", true)
end)

T.test("the package script sends only read commands for typed commands without a confirm", function(c)
  local r = {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
  local fm = IG.fresh("safety-typed", { respond = function(cmd) return r[cmd] end, settle = false })
  for _, cmd in ipairs({ "invclean help", "invclean debug on", "invclean", "invclean sell all",
    "invclean drop", "invclean keep", "invclean debug off", "invclean", "invclean stop", "invclean raw",
    "invclean rules", "invclean cache", "invclean deep", "invclean plan", "invclean plan all",
    "invclean plan sell", "invclean cache clear", "invclean deep sell all",
    "invclean sell", "invclean sell all", "invclean dispose", "invclean dispose all", "invclean cancel",
    "invclean keep", "invclean keep all", "invclean keep boots", "invclean keep 1;sell all",
    "invclean keep 3887193971 x", "invclean confirm", "invclean log", "invclean refused",
    "invclean destroy 3997374231", "invclean unkeep 3887193971",
    "invclean clean", "invclean clean all", "invclean mark 3887193971", "invclean mark all",
    "invclean unmark 3887193971", "invclean marks", "invclean marks clear", "invclean marks clear confirm" }) do
    fm:input(cmd)
    fm:run()
  end
  for _, l in ipairs(require("aard.ic_util").toLines(T.fixture("06_keep_sell_session.txt"))) do
    fm:line(l)
  end
  fm:run()
  allowedOnly(c, fm.sent, "package", true)
  -- Fixture 01 holds only kept, protected and consumable items: no invdetails.
  for _, cmd in ipairs(fm.sent) do
    c.eq(string.find(cmd, "^invdetails"), nil, "nothing in fixture 01 needs details")
  end
end)

T.test("the plan path sends only read commands (fixture 04 inventory, every loot item)", function(c)
  local responses = {
    ["invdata"] = T.fixture("04_post_hunt_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
  -- Every reply carries stray mutating text too.
  for id, block in pairs(require("ic_fixturedata").blocks("05_loot_invdetails.txt")) do
    responses["invdetails " .. string.format("%.0f", id)] = "You sell a bright red ball to Xena for 1 gold.\n"
      .. PROMPT .. block .. "\n" .. PROMPT
  end
  local fm = IG.fresh("safety-plan", { respond = function(cmd) return responses[cmd] end })
  fm.env.aard.config.deepMax = 100
  fm:input("invclean plan all")
  fm:run()
  allowedOnly(c, fm.sent, "plan", true)
  local text = table.concat(fm.echoed)
  c.truthy(string.find(text, "Read-only: the plan sent nothing but invdata/keyring/invdetails.", 1, true), "plan printed")
end)

T.test("scan.isAllowed: still exactly the four read commands", function(c)
  c.eq(scan.ALLOWED, { "^invdata$", "^invdata %d+$", "^keyring data$", "^invdetails %d+$" })
  for _, cmd in ipairs({ "sell 4001833296", "keep 4001833296", "drop 4001833296", "sacrifice 4001833296" }) do
    c.eq(scan.isAllowed(cmd), false, "the scanner never sends " .. cmd)
  end
end)

T.test("the glue's gate: any other string never reaches send()", function(c)
  -- Session C setup: invclean's transport is aard.ic:send (it logs what the
  -- glue's one gate refuses); the executor passes the "invclean" purpose.
  local fm, h = IG.fresh("safety-gate", { respond = function() return nil end, settle = false })
  local ic = fm.env.aard.ic
  local gate = function(cmd) return ic:send(cmd, "invclean") end
  c.eq(ic.gate, fm.env.aard.gateSend, "invclean sends through the one gate")
  local hostile = { "sell all", "drop all", "sacrifice all", "destroy 3997374231", "destroy 3997374231 confirm",
    "confirm", "unkeep 3887193971", "get all 3887193971", "put 1 3887193971", "give 1 bob",
    "sell boots", "sell all.4001833296", "sell 2.4001833296", "sell 1;sell all", "sell 1\nsell all",
    "SELL 1", " sell 1", "sell 1 ", "keep", "", "quit", "sell -1", "eqdata", "invdata x" }
  for _, cmd in ipairs(hostile) do c.eq(gate(cmd), false, cmd) end
  c.eq(fm.sent, {})
  c.eq(#ic.refusedSends, #hostile)
  for _, cmd in ipairs(hostile) do
    if cmd ~= "eqdata" then c.eq(ic:send(cmd), false, "read path: " .. cmd) end   -- eqdata: an aard read
  end
  c.eq(fm.sent, {})
  -- The executor path refuses before the gate too.
  c.eq(ic.executor:sendAction("destroy", 3997374231), nil)
  c.eq(ic.executor:sendAction("sell", "all"), nil)
  c.eq(fm.sent, {})
  fm:run()
  c.truthy(string.find(table.concat(fm.echoed), "refused to send 'sell all' (not an allowed command)", 1, true))
  local log = packager.readFile(h .. "/aard-scripts-data/actions.log")
  c.truthy(string.find(log, "REFUSED destroy 3997374231 confirm", 1, true), "refusals are logged")
end)

-- Source check: the only send() calls are the gate in main.lua, the guarded
-- call in Scanner:sendSafe (scan.lua) and the guarded call in
-- Executor:sendAction (execute.lua). Mutating command text is formed only by
-- actions.build.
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

T.test("source: exactly three send paths, each guarded", function(c)
  -- Session C: aard-scripts' one gate (test_safety.lua counts every module);
  -- invclean's paths are the deep scanner and the executor, through aard.ic.
  local main = string.gsub(src("mudlet/main.lua"), "%-%-[^\n]*", "")
  c.eq(count(main, "[^%w_%.:]send%([^)]"), 1, "main.lua send(")
  c.eq(count(main, "sendAll"), 0)
  c.eq(count(main, "sendGMCP"), 0)
  local gate = body(src("mudlet/main.lua"), "local function gateSend(cmd, purpose)")
  c.truthy(string.find(gate, 'elseif purpose == "invclean" then ok = sender.isAction(cmd)', 1, true), "gate checks the allowlist")
  c.truthy(string.find(gate, "send(cmd, false)", 1, true), "the send is inside the gate")
  local expected = { ic_scan = 1, ic_execute = 1 }
  for _, name in ipairs(packager.moduleNames(T.root)) do
    if string.sub(name, 1, 3) == "ic_" then
      local path = "src/aard/" .. name .. ".lua"
      local text = string.gsub(src(path), "%-%-[^\n]*", "")
      c.eq(count(text, "[%.:]send%(") + count(text, "[^%w_%.:]send%([^)]"), expected[name] or 0, path)
    end
  end
  local scanSend = body(src("src/aard/ic_scan.lua"), "function Scanner:sendSafe(cmd)")
  c.truthy(string.find(scanSend, "if not M.isAllowed(cmd) then", 1, true), "scan guard")
  local exSend = body(src("src/aard/ic_execute.lua"), "function Ex:sendAction(kind, id)")
  c.truthy(string.find(exSend, "local cmd, why = actions.build(kind, id)", 1, true), "built by actions.build")
  c.truthy(string.find(exSend, "if not cmd or not actions.isMutating(cmd) then", 1, true), "execute guard")
  c.eq(count(src("src/aard/ic_execute.lua"), "self%.send%("), 1)
end)

T.test("source: no mutating command text is written anywhere but actions.build", function(c)
  local files = { "mudlet/main.lua" }
  for _, name in ipairs(packager.moduleNames(T.root)) do
    if name == "ic" or string.sub(name, 1, 3) == "ic_" then files[#files + 1] = "src/aard/" .. name .. ".lua" end
  end
  for _, path in ipairs(files) do
    local text = string.gsub(src(path), "%-%-[^\n]*", "")   -- code only, not comments
    for _, word in ipairs({ "sell", "keep", "drop", "sacrifice", "sac", "destroy", "unkeep", "get", "put",
      "give", "junk", "confirm" }) do
      -- A string literal that starts with a command word and a space or "all".
      c.eq(count(text, '"' .. word .. ' '), 0, path .. ': "' .. word .. ' "')
      c.eq(count(text, "'" .. word .. " "), 0, path .. ": '" .. word .. " '")
      c.eq(count(text, '"' .. word .. ' all'), 0, path)
    end
    c.eq(count(text, "all%."), 0, path .. ": all.<x>")
  end
  -- Session C: joined in aard.sender (actionCommand), called only by build
  local build = body(src("src/aard/ic_actions.lua"), "function M.build(kind, id)")
  c.truthy(string.find(build, "local cmd = sender.actionCommand(kind, s)", 1, true), "the one place a command is made")
  local sb = body(src("src/aard/sender.lua"), "function M.actionCommand(kind, id)")
  c.truthy(string.find(sb, 'local cmd = kind .. " " .. t', 1, true), "joined there")
end)

---------------------------------------------------------------------------
-- 0.5.0: aard-inveq present. Its reads (wearable, eqdata, compare, invdata)
-- are sent by inveq itself; invclean's own sends stay the eight forms.

local IW = require("ic_inveqworld")

T.test("with aard-inveq: invclean still sends only the eight forms, and none of inveq's reads", function(c)
  local api = IW.stubApi("ok")
  local fm = IW.fresh("safety-sends", { api = api })
  for _, cmd in ipairs({ "invclean plan", "invclean clean", "invclean confirm", "invclean plan all",
    "invclean clean", "invclean cancel", "invclean keep 4002259091", "invclean mark 4001808540" }) do
    fm:input(cmd)
    fm:run()
  end
  c.eq(api.calls, 4, "plan, clean, plan all, clean asked inveq; confirm/cancel/keep/mark did not")
  allowedOnly(c, fm.sent, "invclean with inveq", false)
  for _, cmd in ipairs(fm.sent) do
    -- Session C: the stub stands in for the built-in eqcheck, so no
    -- wearable/compare; eqdata only in the model's seeding scan
    c.truthy(cmd ~= "wearable" and not string.find(cmd, "^compare"), "not an inveq read: " .. cmd)
  end
end)

T.test("a GEAR-CANDIDATE id never reaches the sell command builder (clean, stale link, crafted call, tampered list)", function(c)
  local fm, world = IW.fresh("safety-candidate", { api = IW.stubApi("ok") })
  local A = fm.env.package.loaded["aard.ic_actions"]
  local built = {}
  local orig = A.build
  A.build = function(kind, id)
    built[#built + 1] = tostring(kind) .. " " .. tostring(A.idString(id))
    return orig(kind, id)
  end
  local function soldSword()
    for _, b in ipairs(built) do
      for _, id in ipairs(IW.SWORDS) do
        if b == "sell " .. string.format("%.0f", id) then return b end
      end
    end
    return nil
  end
  local sword = string.format("%.0f", IW.SWORDS[1])
  fm:input("invclean plan")
  fm:run()
  -- A crafted or stale per-item sell link (the plan prints none for sell).
  fm.env.aard.icClick("sell", sword)
  fm:run()
  c.truthy(IW.has(fm, "aard-inveq says it may be an upgrade"), "refused with the reason")
  -- Typed sell names it.
  fm:input("invclean sell " .. sword)
  fm:run()
  -- clean + confirm: excluded.
  fm:input("invclean clean")
  fm:run()
  -- Tamper with the pending list: push a sword in before confirming.
  local p = fm.env.aard.ic.pending
  c.truthy(p, "a clean list is pending")
  local row
  for _, item in ipairs(fm.env.aard.ic.lastScan.inventory) do
    if string.format("%.0f", item.id) == sword then row = item end
  end
  p.targets[#p.targets + 1] = { id = row.id, name = row.name, level = row.level, type = row.type, category = "GEAR" }
  fm:input("invclean confirm")
  fm:run()
  c.truthy(IW.has(fm, "the clean list is no longer valid, nothing was sent:"), "the tampered batch is cancelled")
  -- A clean confirmed normally sells the rest, never a sword.
  fm:input("invclean clean")
  fm:run()
  fm:input("invclean confirm")
  fm:run()
  c.eq(soldSword(), nil, "never built: " .. tostring(soldSword()))
  for _, cmd in ipairs(fm.sent) do
    for _, id in ipairs(IW.SWORDS) do c.truthy(cmd ~= "sell " .. string.format("%.0f", id), cmd) end
  end
  for _, id in ipairs(IW.SWORDS) do c.eq(world.has(id), true) end
  c.truthy(#IW.mutating(fm) > 0, "the rest was sold")
  -- Explicit user actions stay allowed: keep by id, mark for disposal.
  fm:input("invclean keep " .. sword)
  fm:run()
  local kept = false
  for _, cmd in ipairs(fm.sent) do if cmd == "keep " .. sword then kept = true end end
  c.truthy(kept, "typed keep is sent")
  c.eq(world.rows[#world.rows - 2], sword .. ",K,a long sword,8,5,0,-1,-1", "and kept")
  local other = string.format("%.0f", IW.SWORDS[2])
  fm:input("invclean mark " .. other)
  fm:run()
  c.truthy(IW.has(fm, "marked for disposal: a long sword (id " .. other .. ")"), "mark allowed")
end)
