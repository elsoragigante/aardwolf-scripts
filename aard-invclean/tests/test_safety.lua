-- Session 1 is read-only: no command but invdata, invdata <id> and keyring
-- data may ever be sent. These tests fail if any other command string is sent
-- by the scanner or the package script.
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
    c.truthy(ok, label .. ": unexpected command sent: " .. tostring(cmd))
  end
end

T.test("isAllowed: only the three read commands", function(c)
  for _, cmd in ipairs({ "invdata", "invdata 3887193971", "keyring data" }) do
    c.eq(scan.isAllowed(cmd), true, cmd)
  end
  for _, cmd in ipairs({ "sell all", "sell boots", "drop boots", "sacrifice boots", "sac boots",
    "destroy boots", "keep bag", "unkeep bag", "get all bag", "put all bag", "give x bob",
    "junk boots", "invdata; sell all", "invdata\nsell all", "invdata 1 sell", "keyring get key",
    "keyring data x", " invdata", "invdata ", "invdetails 1", "eqdata", "", nil, 42 }) do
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
  local fm = fakemudlet.new{ home = T.root .. "/build/test-home-safety", responses = {
    ["invdata"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  } }
  fm:load(packager.script(T.root, "test"))
  for _, cmd in ipairs({ "invclean help", "invclean debug on", "invclean", "invclean sell all",
    "invclean drop", "invclean keep", "invclean debug off", "invclean", "invclean stop", "invclean raw" }) do
    fm:input(cmd)
    fm:run()
  end
  for _, l in ipairs(require("invclean.util").toLines(T.fixture("06_keep_sell_session.txt"))) do
    fm:line(l)
  end
  fm:run()
  allowedOnly(c, fm.sent, "package")
  c.eq(#fm.sent, 6, "two scans of three commands")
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
