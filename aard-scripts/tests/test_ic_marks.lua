-- Ported from aard-invclean 0.5.0 (tests/test_marks.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.marks: marks.lua (disposal marks and shop refusals).
local T = require("testlib")
local marks = require("aard.ic_marks")
local W = require("ic_actionworld")

local ID = W.ID
local dir = T.root .. "/build/test-marks"
os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')

local function row(id) return W.row(W.scan(), id) end
local function write(name, body)
  local f = assert(io.open(dir .. "/" .. name, "w"))
  f:write(body)
  f:close()
  return dir .. "/" .. name
end

T.test("round trip: dispose and refused entries, ids above 2^31", function(c)
  local m = marks.new()
  m:markDispose(row(ID.skirt), "user", 100)
  m:markRefused(row(ID.ring), "Master Weaponsmith Xena", 200)
  c.eq(m:get(ID.skirt), { name = "a businesslike skirt", level = 22, type = 7, kind = "dispose",
    reason = "user", time = 100 })
  c.eq(m:get("4100000029").keeper, "Master Weaponsmith Xena")
  c.eq(m:get(ID.ring).reason, "refused by Master Weaponsmith Xena")
  c.eq(m:save(dir .. "/marks.lua"), true)
  local loaded, warn = marks.load(dir .. "/marks.lua")
  c.eq(warn, nil)
  c.eq(loaded.entries, m.entries)
  local none, w0 = marks.load(dir .. "/none.lua")
  c.eq({ none:count(), w0 }, { 0, nil })
end)

T.test("a refusal never replaces a disposal mark; marking a refused item keeps the keeper", function(c)
  local m = marks.new()
  m:markDispose(row(ID.skirt), "user", 1)
  m:markRefused(row(ID.skirt), "Xena", 2)
  c.eq(m:get(ID.skirt).kind, "dispose")
  m:markRefused(row(ID.ring), "Xena", 3)
  m:markDispose(row(ID.ring), "refused by Xena", 4)
  c.eq({ m:get(ID.ring).kind, m:get(ID.ring).reason, m:get(ID.ring).keeper }, { "dispose", "refused by Xena", "Xena" })
  c.eq(marks.isManual("user"), true)
  c.eq(marks.isManual("refused by Xena"), true)
  c.eq(marks.isManual("nosell"), false)
end)

T.test("corrupt, hostile and wrong-shape files are ignored with one warning", function(c)
  for _, body in ipairs({ "return {", "\0\1garbage", "os.exit(1)", "error('x')", "return 5",
    "return { version = 9, entries = {} }", "return { version = 1, entries = 'x' }" }) do
    local m, w = marks.load(write("bad.lua", body))
    c.eq(m:count(), 0, body)
    c.truthy(w and string.find(w, "ignored", 1, true), body .. " -> " .. tostring(w))
  end
  local m, w = marks.load(write("partial.lua", 'return { version = 1, entries = {'
    .. '["1"] = { kind = "dispose", reason = "user", name = "x", level = 1, type = 7 },'
    .. '["x"] = { kind = "dispose", reason = "user", name = "x", level = 1, type = 7 },'
    .. '["2"] = { kind = "destroy", reason = "user", name = "x", level = 1, type = 7 } } }'))
  c.eq(m:count(), 1)
  c.truthy(string.find(w, "2 bad entries ignored", 1, true), w)
end)

T.test("cleanup: vanished ids go, kept items lose their disposal mark", function(c)
  local m = marks.new()
  m:markDispose(row(ID.skirt), "user", 1)
  m:markDispose(row(ID.ball), "user", 1)
  m:markRefused(row(ID.ring), "Xena", 1)
  m:markDispose({ id = 4100000999, name = "gone", level = 1, type = 6 }, "user", 1)
  local rows = {}
  for _, r in ipairs(W.ROWS) do
    if string.find(r, "^4100000011") then rows[#rows + 1] = (string.gsub(r, "^4100000011,,", "4100000011,K,"))
    else rows[#rows + 1] = r end
  end
  c.eq(m:cleanup(W.scan(rows)), 2)
  c.eq(m:get(4100000999), nil, "vanished")
  c.eq(m:get(ID.ball), nil, "now kept")
  c.truthy(m:get(ID.skirt) and m:get(ID.ring), "the rest stays")
  -- An item now inside a bag is no longer carried at the top level.
  c.eq(m:cleanup(W.scan(W.ROWS, { W.BAG_ROWS[1] })), 0)
  c.eq(m:cleanup({ status = "failed" }), 0, "no inventory: nothing removed")
end)

T.test("syncAuto: adds and updates automatic marks, removes stale ones, never touches manual ones", function(c)
  local m = marks.new()
  m:markDispose(row(ID.skirt), "user", 1)
  m:markDispose(row(ID.ball), "rule", 1)          -- the rule was removed since
  local auto = { ["4100000015"] = { item = row(ID.boots), reason = "nosell" },
    ["4100000012"] = { item = row(ID.skirt), reason = "rule" } }
  c.eq(m:syncAuto(auto, 5), true)
  c.eq(m:get(ID.ball), nil, "stale automatic mark removed")
  c.eq(m:get(ID.boots).reason, "nosell")
  c.eq(m:get(ID.skirt).reason, "user", "manual mark kept")
  c.eq(m:syncAuto(auto, 6), false, "nothing changes the second time")
  local s = m:summary()
  c.eq(s, { dispose = { user = 1, nosell = 1 }, refused = 0, total = 2 })
end)
