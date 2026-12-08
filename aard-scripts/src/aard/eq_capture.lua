-- aard.eq_capture (ported from aard-inveq 0.5.1, inveq.capture): a line-at-a-time state machine that collects one game
-- response block and parses it. Lua 5.1, no Mudlet APIs.
--
-- Nothing is collected unless a request is pending: the caller says which kind
-- of block it expects (expect), then feeds every incoming line (feed). Lines
-- before the block starts, and stray lines inside it (a tell, a channel
-- message), are not consumed, so the caller leaves them on screen.
--
-- Kinds and how their blocks are recognised:
--   wearable    starts at the "Num Keyword" header, the dash line or a row;
--               ends at the first non-row line after at least one row
--   eqdata      {eqdata} ... {/eqdata}
--   invdata     {invdata} ... {/invdata}
--   invdetails  {invdetails} ... {/invdetails}
--   compare     starts at "Comparing worn '...'", ends at "[ N items listed ]",
--               "No matching items found." or "You have nothing worn on your
--               ..." (that last one may follow a prompt on the same line, and
--               is a whole block by itself)
--
-- Usage:
--   local m = capture.new{ clock = os.time, promptPattern = config.promptPattern }
--   local id = m:expect("compare", { timeout = 5, onDone = function(result) end })
--   for each line: local consumed, hide = m:feed(line)
--   m:timeout(id)   -- called by the owner's timer; finishes with status "timeout"
--   m:tick(now)     -- alternative: time out by clock
--   m:cancel()      -- finishes with status "cancelled"
--
-- result = { id, kind, status = "ok"|"timeout"|"cancelled", lines, parsed, meta }
--   lines  : the block's lines, prompt prefix removed
--   parsed : the parser's output (status "ok" only)
local wearable = require("aard.eq_wearable")
local itemdata = require("aard.eq_itemdata")
local compare = require("aard.eq_compare")
local invdetails = require("aard.eq_invdetails")
local util = require("aard.util")

local M = {}

M.KINDS = { wearable = true, eqdata = true, invdata = true, invdetails = true, compare = true }
M.DEFAULT_PROMPT = "^%[%d+/%d+hp .-%] >"
M.DEFAULT_TIMEOUT = 5

local Machine = {}
Machine.__index = Machine

function M.new(opts)
  opts = opts or {}
  local m = setmetatable({}, Machine)
  m.clock = opts.clock or os.time
  m.promptPattern = opts.promptPattern or M.DEFAULT_PROMPT
  m.defaultTimeout = opts.timeout or M.DEFAULT_TIMEOUT
  m.nextId = 0
  m.req = nil       -- the pending request
  m.tail = nil -- after a block: "blank" or "footer" (see feed)
  return m
end

-- True when the line contains the game prompt. Such lines are never hidden.
function Machine:hasPrompt(line)
  return string.find(line, self.promptPattern) ~= nil
end

-- The line with a leading prompt removed (the "reply shares the prompt's line" quirk).
function Machine:body(line)
  local s, e = string.find(line, self.promptPattern)
  if s then
    return (string.gsub(string.sub(line, e + 1), "^ ", "", 1))
  end
  return line
end

function Machine:isPending()
  return self.req ~= nil
end

-- True when feed() wants to see lines: a request is pending, or a block just
-- ended and blank lines (or a compare's "See 'compare ..." footer) may follow.
function Machine:wantsLines()
  return self.req ~= nil or self.tail ~= nil
end

-- Start a request. Returns its id, or nil, "busy" / "unknown kind".
--   meta.timeout  : seconds (default from new())
--   meta.wearable : parsed wearable table, used for eqdata/invdata slot mapping
--   meta.onDone   : function(result)
function Machine:expect(kind, meta)
  if self.req then return nil, "busy" end
  if not M.KINDS[kind] then return nil, "unknown kind" end
  meta = meta or {}
  self.nextId = self.nextId + 1
  self.req = {
    id = self.nextId,
    kind = kind,
    meta = meta,
    timeout = meta.timeout or self.defaultTimeout,
    startedAt = self.clock(),
    started = false,
    rows = 0,
    lines = {},
  }
  return self.nextId
end

local function parse(req)
  local kind, lines, meta = req.kind, req.lines, req.meta
  if kind == "wearable" then return wearable.parse(lines) end
  if kind == "eqdata" then return itemdata.parseEqdata(lines, meta.wearable) end
  if kind == "invdata" then return itemdata.parseInvdata(lines, meta.wearable) end
  if kind == "invdetails" then return invdetails.parse(lines) end
  if kind == "compare" then return compare.parse(lines) end
end

function Machine:finish(status)
  local req = self.req
  if not req then return nil end
  self.req = nil
  local result = {
    id = req.id,
    kind = req.kind,
    status = status,
    lines = req.lines,
    meta = req.meta,
    elapsed = self.clock() - req.startedAt,
  }
  if status == "ok" then result.parsed = parse(req) end
  if req.meta.onDone then req.meta.onDone(result) end
  return result
end

-- Time out request `id` if it is still the pending one.
function Machine:timeout(id)
  if self.req and (id == nil or self.req.id == id) then
    return self:finish("timeout")
  end
  return nil
end

-- Time out the pending request if its time is up by the clock.
function Machine:tick(now)
  local req = self.req
  if req and (now or self.clock()) - req.startedAt >= req.timeout then
    return self:finish("timeout")
  end
  return nil
end

function Machine:cancel()
  self.tail = nil
  return self:finish("cancelled")
end

---------------------------------------------------------------------------
-- Per-kind line handling. Each returns "skip" (not ours), "take" (part of
-- the block) or "end" (part of the block, and the last line), or
-- "end-skip" (block over; this line is not part of it).

local function isBlank(s) return string.find(s, "^%s*$") ~= nil end

local function taggedStep(req, body)
  local t = util.trim(body)
  local open, close = "{" .. req.kind .. "}", "{/" .. req.kind .. "}"
  if not req.started then
    if t == open then req.started = true; return "take" end
    return "skip"
  end
  if t == close then return "end" end
  if req.kind == "invdetails" then
    if string.find(t, "^{%a+}") then return "take" end
    return "skip"
  end
  if itemdata.parseLine(t) then return "take" end
  return "skip"
end

local function isWearableHeader(body)
  return string.find(body, "^%s*Num%s+Keyword") ~= nil
    or string.find(body, "^%s*%-%-%-%s+%-%-%-") ~= nil
end

local function wearableStep(req, body)
  if wearable.parseRow(body) then
    req.started = true
    req.rows = req.rows + 1
    return "take"
  end
  if isWearableHeader(body) then
    if req.rows > 0 then return "end-skip" end
    req.started = true
    return "take"
  end
  if req.rows > 0 then
    -- The table has no end marker: the first other line closes it. A blank
    -- line is hidden with the block; anything else (a prompt) is left alone.
    if isBlank(body) then return "end" end
    return "end-skip"
  end
  return "skip"
end

local function compareStep(req, body)
  local kind = compare.endMarker(body)
  if not req.started then
    if compare.isStart(body) then req.started = true; return "take" end
    if kind == "empty" then req.started = true; return "end" end
    return "skip"
  end
  if kind then
    req.listedEnd = (kind == "listed")
    return "end"
  end
  if isBlank(body)
    or string.find(body, "^%s*Wear Location%s+Lvl")
    or string.find(body, "^%-+ %-%-%-")
    or compare.parseRow(body, req.col1Width) then
    local dashes = string.match(body, "^(%-+) %-%-%-")
    if dashes then req.col1Width = #dashes end
    return "take"
  end
  return "skip"
end

local STEP = {
  wearable = wearableStep,
  eqdata = taggedStep,
  invdata = taggedStep,
  invdetails = taggedStep,
  compare = compareStep,
}

-- Feed one line. Returns consumed, hide:
--   consumed : the line belongs to a captured block
--   hide     : consumed, and safe to remove from the screen (never true for a
--              line containing the prompt)
function Machine:feed(line)
  line = string.gsub(tostring(line or ""), "\r$", "")
  local body = self:body(line)
  local hasPrompt = self:hasPrompt(line)

  -- Just after a block: hide blank lines, and a compare's footer, up to the
  -- next line with text or a prompt.
  if self.tail then
    if hasPrompt or not isBlank(body) then
      local footer = self.tail == "footer" and string.find(body, "^See 'compare")
      if not footer then self.tail = nil end
      if footer then return true, not hasPrompt end
    else
      return true, true
    end
  end

  local req = self.req
  if not req then return false, false end

  -- Blank lines before the block starts (the reply's leading newline).
  if not req.started and isBlank(body) and not hasPrompt then
    return true, true
  end

  local step = STEP[req.kind](req, body)
  if step == "skip" then return false, false end
  if step == "end-skip" then
    self:finish("ok")
    return false, false
  end
  req.lines[#req.lines + 1] = body
  if step == "end" then
    self.tail = (req.kind == "compare" and req.listedEnd) and "footer" or "blank"
    self:finish("ok")
  end
  return true, not hasPrompt
end

return M
