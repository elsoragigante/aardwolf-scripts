local T = require("testlib")
local recorder = require("aard.eq_recorder")
local report = require("aard.eq_report")
local mock = require("eqmock")

local PROMPT = mock.PROMPT

local function newRec()
  local box = { now = 0 }
  box.rec = recorder.new{ clock = function() return box.now end, idle = 2, max = 20 }
  return box
end

T.test("skips the previous prompt, stops at the next prompt", function(c)
  local b = newRec()
  b.rec:start("compare head wearable")
  c.eq(b.rec:feed(PROMPT), false)
  c.eq(b.rec:feed(""), false)
  c.eq(b.rec:feed("Comparing worn 'Small face mask' to worn/inventory items:"), false)
  c.eq(b.rec:feed(""), false)
  c.eq(b.rec:feed("[ 4 items listed ]"), false)
  c.eq(b.rec:feed(PROMPT), true)
  c.eq(b.rec.status, "done")
  c.eq(b.rec.lines, { "Comparing worn 'Small face mask' to worn/inventory items:", "", "[ 4 items listed ]" })
  c.eq(b.rec:text(), "Comparing worn 'Small face mask' to worn/inventory items:\n\n[ 4 items listed ]\n")
  c.eq(b.rec:feed("later line"), false)
  c.eq(#b.rec.lines, 3)
end)

T.test("reply sharing the previous prompt's line is kept raw; idle ends it", function(c)
  local b = newRec()
  b.rec:start("compare second wearable")
  local line = PROMPT .. "You have nothing worn on your dual wielded."
  c.eq(b.rec:feed(line), false)
  c.eq(b.rec.lines, { line })
  b.now = 1.9
  c.eq(b.rec:tick(), false)
  b.now = 2.0
  c.eq(b.rec:tick(), true)
  c.eq(b.rec.status, "idle")
end)

T.test("no output at all: max time ends it", function(c)
  local b = newRec()
  b.rec:start("look")
  b.now = 19
  c.eq(b.rec:tick(), false, "idle does not count before output")
  b.now = 20
  c.eq(b.rec:tick(), true)
  c.eq(b.rec.status, "timeout")
  c.eq(b.rec:text(), "")
end)

T.test("file name and slug", function(c)
  c.eq(recorder.slug("compare lear wearable"), "compare_lear_wearable")
  c.eq(recorder.slug("  Invdetails 123/456!! "), "invdetails_123_456")
  c.eq(recorder.slug("!!!"), "command")
  c.eq(#recorder.slug(string.rep("a", 60)), 40)
  c.eq(recorder.fileName("20261207-174500", "compare lear wearable"),
    "20261207-174500_compare_lear_wearable.txt")
end)

T.test("report summary lines", function(c)
  local lines = report.summary({
    status = "ok", slots = { "head", "body" }, errors = { "compare body: timeout" },
    compares = {
      head = { status = "ok", worn = { score = 25 }, candidates = { {}, {}, {}, {} } },
      body = { status = "timeout", candidates = {} },
    },
    invdata = { items = { {}, {} } },
  })
  c.eq(lines[1], "inveq scan: ok, 2 slots compared, 1 error")
  c.eq(lines[2], "slot      status      worn  candidates")
  c.eq(lines[3], "head      ok            25           4")
  c.eq(lines[4], "body      timeout        -           0")
  c.eq(lines[5], "invdata: 2 carried items")
  c.eq(lines[6], "error: compare body: timeout")
end)

T.test("report: a stopped scan counts only the slots compared", function(c)
  local lines = report.summary({
    status = "stopped", slots = { "head", "body", "feet" }, errors = {},
    compares = { head = { status = "ok", worn = { score = 25 }, candidates = {} } },
  })
  c.eq(lines[1], "inveq scan: stopped, 1 of 3 slots compared, 0 errors")
  c.eq(lines[4], "body      not run   ")
end)
