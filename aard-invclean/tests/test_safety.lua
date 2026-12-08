-- The package is read-only: no command but invdata, invdata <id>, keyring
-- data and invdetails <id> may ever be sent. These tests fail if any other
-- command string is sent by the scanner or the package script.
local T = require("testlib")
local scan = require("invclean.scan")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local mock = require("mock")

local PROMPT = mock.PROMPT

local function allowedOnly(c, sent, label)
  c.truthy(#sent > 0, label .. ": something was sent")
  for _, cmd in ipairs(sent) do
    local ok = cmd == "invdata" or cmd == "keyring data" or string.find(cmd, "^invdata %d+$") ~= nil
      or string.find(cmd, "^invdetails %d+$") ~= nil
    c.truthy(ok, label .. ": unexpected command sent: " .. tostring(cmd))
  end
end

T.test("isAllowed: exactly the four read commands", function(c)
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
  local m = mock.new{ responses = {
    ["invdata"] = T.fixture("06_keep_sell_session.txt") .. "\n" .. T.fixture("07_unkept_and_boots_refusal.txt"),
    ["keyring data"] = T.fixture("01_batch_listing.txt"),
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt"),
  } }
  local s = scan.new{ send = m.send, timer = m.timer, cancelTimer = m.cancelTimer, clock = m.clock }
  m.target = s
  local result
  s:scan(function(r) result = r end)
  m:run()
  c.eq(result.status, "ok")
  c.eq(#result.inventory, 13)
  allowedOnly(c, m.sent, "scanner")
end)

T.test("the package script sends only read commands, whatever the user types", function(c)
  os.execute('rm -rf "' .. T.root .. '/build/test-home-safety"')
  local fm = fakemudlet.new{ home = T.root .. "/build/test-home-safety", responses = {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  } }
  fm:load(packager.script(T.root, "test"))
  for _, cmd in ipairs({ "invclean help", "invclean debug on", "invclean", "invclean sell all",
    "invclean drop", "invclean keep", "invclean debug off", "invclean", "invclean stop", "invclean raw",
    "invclean rules", "invclean cache", "invclean deep", "invclean plan", "invclean plan all",
    "invclean plan sell", "invclean cache clear", "invclean deep sell all" }) do
    fm:input(cmd)
    fm:run()
  end
  for _, l in ipairs(require("invclean.util").toLines(T.fixture("06_keep_sell_session.txt"))) do
    fm:line(l)
  end
  fm:run()
  allowedOnly(c, fm.sent, "package")
  -- Fixture 01 holds only kept, protected and consumable items: no invdetails.
  for _, cmd in ipairs(fm.sent) do
    c.eq(string.find(cmd, "^invdetails"), nil, "nothing in fixture 01 needs details")
  end
end)

T.test("the plan path sends only read commands (fixture 04 inventory, every loot item)", function(c)
  os.execute('rm -rf "' .. T.root .. '/build/test-home-safety2"')
  local responses = {
    ["invdata"] = T.fixture("04_post_hunt_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
  -- Every reply carries stray mutating text too.
  for id, block in pairs(require("fixturedata").blocks("05_loot_invdetails.txt")) do
    responses["invdetails " .. string.format("%.0f", id)] = "You sell a bright red ball to Xena for 1 gold.\n"
      .. PROMPT .. block .. "\n" .. PROMPT
  end
  local fm = fakemudlet.new{ home = T.root .. "/build/test-home-safety2", responses = responses }
  fm:load(packager.script(T.root, "test"))
  fm.env.invclean.config.deepMax = 100
  fm:input("invclean plan all")
  fm:run()
  allowedOnly(c, fm.sent, "plan")
  local text = table.concat(fm.echoed)
  c.truthy(string.find(text, "Dry run: nothing was sent except read-only commands.", 1, true), "plan printed")
end)

-- Source check: the only send() calls are the scanner's transport (main.lua)
-- and the guarded call inside Scanner:sendSafe (scan.lua).
T.test("source: one send() in the glue, one guarded send in scan.lua", function(c)
  local function count(path, pattern)
    local src = packager.readFile(T.root .. "/" .. path)
    local n = 0
    for _ in string.gmatch(src, pattern) do n = n + 1 end
    return n
  end
  c.eq(count("mudlet/main.lua", "[^%w_]send%([^)]"), 1, "main.lua send(")
  c.eq(count("mudlet/main.lua", "sendAll"), 0)
  for _, name in ipairs(packager.moduleNames(T.root)) do
    local path = "src/invclean/" .. name .. ".lua"
    local expected = (name == "scan") and 1 or 0
    c.eq(count(path, "[%.:]send%(") + count(path, "[^%w_%.:]send%([^)]"), expected, path)
  end
end)
