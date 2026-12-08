local T = require("testlib")
local capture = require("aard.eq_capture")
local util = require("aard.util")
local mock = require("eqmock")

local PROMPT = mock.PROMPT

-- Feed every line; returns the result passed to onDone, and a per-line log.
local function runBlock(kind, text, meta)
  local now = 0
  local m = capture.new{ clock = function() return now end }
  local result
  meta = meta or {}
  meta.onDone = function(r) result = r end
  m:expect(kind, meta)
  local log = {}
  for _, line in ipairs(util.toLines(text)) do
    local consumed, hide = m:feed(line)
    log[#log + 1] = { line = line, consumed = consumed, hide = hide }
  end
  return result, log, m
end

T.test("no request pending: lines pass through untouched", function(c)
  local m = capture.new{}
  c.eq({ m:feed("{eqdata}") }, { false, false })
  c.eq({ m:feed("Comparing worn 'x' to worn/inventory items:") }, { false, false })
  c.eq(m:wantsLines(), false)
end)

T.test("compare body: ok, 8 candidates, footer hidden after the end", function(c)
  local r, log, m = runBlock("compare", T.fixture("from-inveq/compare_body_wearable.txt"))
  c.eq(r.status, "ok")
  c.eq(r.parsed.status, "ok")
  c.eq(#r.parsed.candidates, 8)
  c.eq(r.parsed.candidates[1].id, 4000199195)
  -- The "See 'compare ..." footer follows the end marker: still hidden.
  local footer
  for _, e in ipairs(log) do
    if string.find(e.line, "^See 'compare") then footer = e end
  end
  c.eq(footer.consumed, true, "footer consumed")
  c.eq(footer.hide, true, "footer hidden")
  -- The trailing prompt is not part of the block.
  c.eq(log[#log].line, PROMPT)
  c.eq(log[#log].consumed, false)
  c.eq(m:wantsLines(), false)
end)

T.test("compare second: 'nothing worn' after a prompt is a block, never hidden", function(c)
  local r, log = runBlock("compare", T.fixture("from-inveq/compare_second_wearable.txt"))
  c.eq(r.status, "ok")
  c.eq(r.parsed.status, "empty")
  c.eq(r.parsed.emptySlotText, "dual wielded")
  c.eq(log[1].consumed, true)
  c.eq(log[1].hide, false, "line contains the prompt")
end)

T.test("compare waist: ends at 'No matching items found.'", function(c)
  local r = runBlock("compare", T.fixture("from-inveq/compare_waist_wearable.txt"))
  c.eq(r.parsed.status, "none")
  c.eq(r.parsed.worn.id, 3887153425)
end)

T.test("compare: a stray line inside the block is left alone", function(c)
  local lines = util.toLines(T.fixture("from-inveq/compare_head_wearable.txt"))
  table.insert(lines, 7, "Bob tells you 'hello'")
  local r, log = runBlock("compare", lines)
  c.eq(r.status, "ok")
  c.eq(#r.parsed.candidates, 4)
  c.eq(log[7].line, "Bob tells you 'hello'")
  c.eq(log[7].consumed, false)
  c.eq(log[7].hide, false)
end)

T.test("wearable: ends at the prompt after the rows; prompt not consumed", function(c)
  local text = "Some earlier line\n" .. T.fixture("from-inveq/wearable.txt") .. "\n" .. PROMPT
  local r, log = runBlock("wearable", text)
  c.eq(r.status, "ok")
  c.eq(#r.parsed.order, 30)
  c.eq(log[1].consumed, false, "line before the block")
  c.eq(log[2].consumed, true, "header")
  c.eq(log[#log].line, PROMPT)
  c.eq(log[#log].consumed, false)
  c.eq(log[#log].hide, false)
end)

T.test("wearable: a blank line ends it and is hidden", function(c)
  local r, log = runBlock("wearable", T.fixture("from-inveq/wearable.txt") .. "\n\n" .. PROMPT)
  c.eq(r.status, "ok")
  local first
  for _, e in ipairs(log) do
    if e.line == "" then first = e; break end
  end
  c.eq(first.consumed, true, "first blank line closes the table")
  c.eq(first.hide, true)
  c.eq(log[#log].consumed, false, "prompt")
end)

T.test("eqdata: tags, prompt-prefixed opening tag, stray line", function(c)
  local lines = util.toLines(T.fixture("from-inveq/eqdata.txt"))
  lines[1] = PROMPT .. lines[1] -- "{eqdata}" sharing the prompt's line
  table.insert(lines, 4, "[Gossip] Someone: hi")
  local wear = require("aard.eq_wearable").parse(T.fixture("from-inveq/wearable.txt"))
  local r, log = runBlock("eqdata", lines, { wearable = wear })
  c.eq(r.status, "ok")
  c.eq(#r.parsed.items, 24)
  c.eq(r.parsed.bySlot.body.id, 3941932836)
  c.eq(log[1].consumed, true)
  c.eq(log[1].hide, false, "prompt line kept")
  c.eq(log[4].consumed, false, "stray line")
end)

T.test("invdata and invdetails blocks", function(c)
  local r = runBlock("invdata", T.fixture("from-inveq/invdata.txt"))
  c.eq(r.status, "ok")
  c.truthy(#r.parsed.items > 10, "items")
  local d = runBlock("invdetails", T.fixture("from-inveq/invdetails.txt"))
  c.eq(d.status, "ok")
  c.eq(#d.parsed, 1, "first block only")
  c.eq(d.parsed[1].id, 3941777200)
end)

T.test("timeout: tick past the limit reports status timeout", function(c)
  local now = 0
  local m = capture.new{ clock = function() return now end, timeout = 5 }
  local result
  m:expect("compare", { onDone = function(r) result = r end })
  m:feed("Comparing worn 'x' to worn/inventory items:")
  now = 4.9
  c.eq(m:tick(), nil)
  now = 5
  m:tick()
  c.eq(result.status, "timeout")
  c.eq(result.parsed, nil)
  c.eq(#result.lines, 1)
  c.eq(m:isPending(), false)
end)

T.test("expect while pending is refused; cancel frees it", function(c)
  local m = capture.new{}
  c.truthy(m:expect("eqdata"), "first")
  c.eq({ m:expect("invdata") }, { nil, "busy" })
  local r = m:cancel()
  c.eq(r.status, "cancelled")
  c.truthy(m:expect("invdata"), "after cancel")
end)

T.test("timeout(id) ignores a stale id", function(c)
  local m = capture.new{}
  local first = m:expect("eqdata")
  m:cancel()
  m:expect("invdata")
  c.eq(m:timeout(first), nil)
  c.eq(m:isPending(), true)
end)

T.test("blank lines just before and after a block are hidden; prompts never", function(c)
  local stream = {
    PROMPT,                          -- the previous prompt, ended by the reply's newline
    "",                              -- the reply's leading blank line
    "Comparing worn 'a Viper Skin Belt' to worn/inventory items:",
    "",
    "Wear Location   Lvl Item Description               Object Id    Score",
    "--------------- --- ------------------------------ ---------- -------",
    "** This Item **   1 a Viper Skin Belt              3887153425      50",
    "--------------- --- ------------------------------ ---------- -------",
    "No matching items found.",
    "",
    "",
    PROMPT,
    "",
    "You hear a bird.",               -- later gameplay: left alone
  }
  local r, log, m = runBlock("compare", stream)
  c.eq(r.parsed.status, "none")
  local shown = {}
  for _, e in ipairs(log) do
    if not e.hide then shown[#shown + 1] = e.line end
  end
  c.eq(shown, { PROMPT, PROMPT, "", "You hear a bird." })
  c.eq(m:wantsLines(), false)
end)
