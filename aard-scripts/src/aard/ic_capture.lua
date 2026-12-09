-- aard.ic_capture (ported from aard-invclean 0.5.0, invclean.capture): a line-at-a-time state machine that collects one tagged
-- game response block and parses it. Lua 5.1, no Mudlet APIs. Adapted from
-- aard-inveq (inveq.capture), reduced to tagged blocks.
--
-- Nothing is collected unless a request is pending: the caller says which
-- block it expects (expect), then feeds every incoming line (feed). Lines
-- before the block starts, and stray lines inside it (a tell, a channel
-- message), are not consumed, so the caller leaves them on screen.
--
-- Kinds:
--   invdata   {invdata} ... {/invdata}, or with meta.containerId
--             {invdata <id>} ... {/invdata}
--   keyring   {keyring} ... {/keyring}
--   invdetails {invdetails} ... {/invdetails}: tag lines only ({invheader},
--             {statmod}, ...); `items` stays empty, the caller parses `lines`
-- The opening tag may follow a prompt on the same line ("[...] > {keyring}").
--
--   local m = capture.new{ clock = os.time, promptPattern = config.promptPattern }
--   local id = m:expect("invdata", { containerId = 123, onDone = function(result) end })
--   for each line: local consumed, hide = m:feed(line)
--   m:timeout(id)   -- called by the owner's timer; finishes with status "timeout"
--   m:cancel()      -- finishes with status "cancelled"
--
-- result = { id, kind, status = "ok"|"timeout"|"cancelled", lines, items, meta }
--   lines : the block's lines, prompt prefix removed
--   items : parsed rows (status "ok" only), see invclean.itemdata
local itemdata = require("aard.itemdata")
local util = require("aard.ic_util")

local M = {}

M.KINDS = { invdata = true, keyring = true, invdetails = true }
M.DEFAULT_PROMPT = util.PROMPT_PATTERN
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
  m.tail = false    -- just after a block: hide the blank lines that follow
  return m
end

function Machine:hasPrompt(line)
  return string.find(line, self.promptPattern) ~= nil
end

function Machine:isPending()
  return self.req ~= nil
end

-- True when feed() wants to see lines.
function Machine:wantsLines()
  return self.req ~= nil or self.tail
end

-- Start a request. Returns its id, or nil, "busy" / "unknown kind".
--   meta.containerId : for invdata of a container
--   meta.timeout     : seconds (default from new())
--   meta.onDone      : function(result)
function Machine:expect(kind, meta)
  if self.req then return nil, "busy" end
  if not M.KINDS[kind] then return nil, "unknown kind" end
  meta = meta or {}
  self.nextId = self.nextId + 1
  self.req = {
    id = self.nextId,
    kind = kind,
    containerId = meta.containerId,
    meta = meta,
    timeout = meta.timeout or self.defaultTimeout,
    startedAt = self.clock(),
    started = false,
    lines = {},
    items = {},
  }
  return self.nextId
end

function Machine:finish(status)
  local req = self.req
  if not req then return nil end
  self.req = nil
  local result = {
    id = req.id,
    kind = req.kind,
    containerId = req.containerId,
    status = status,
    lines = req.lines,
    meta = req.meta,
    elapsed = self.clock() - req.startedAt,
  }
  if status == "ok" then result.items = req.items end
  if req.meta.onDone then req.meta.onDone(result) end
  return result
end

function Machine:timeout(id)
  if self.req and (id == nil or self.req.id == id) then
    return self:finish("timeout")
  end
  return nil
end

function Machine:tick(now)
  local req = self.req
  if req and (now or self.clock()) - req.startedAt >= req.timeout then
    return self:finish("timeout")
  end
  return nil
end

function Machine:cancel()
  self.tail = false
  return self:finish("cancelled")
end

local function isBlank(s) return string.find(s, "^%s*$") ~= nil end

-- "skip" (not ours), "take" (part of the block) or "end" (the closing tag).
local function step(req, body)
  local tag = itemdata.parseTag(body)
  if not req.started then
    if tag and not tag.closing and tag.kind == req.kind and tag.containerId == req.containerId then
      req.started = true
      return "take"
    end
    return "skip"
  end
  if tag and tag.closing and tag.kind == req.kind then return "end" end
  if req.kind == "invdetails" then
    -- {invheader}..., {statmod}..., any other tag line; never untagged text.
    if string.find(util.trim(body), "^{[%w_]+}") then return "take" end
    return "skip"
  end
  local item = itemdata.parseLine(body, req.containerId)
  if item then
    req.items[#req.items + 1] = item
    return "take"
  end
  return "skip"
end

-- Feed one line. Returns consumed, hide:
--   consumed : the line belongs to a captured block
--   hide     : consumed, and safe to remove from the screen (never true for
--              a line containing the prompt)
function Machine:feed(line)
  line = string.gsub(tostring(line or ""), "\r$", "")
  local body = util.stripPrompt(line, self.promptPattern)
  local hasPrompt = self:hasPrompt(line)

  -- Just after a block: hide blank lines up to the next line with text or a prompt.
  if self.tail then
    if hasPrompt or not isBlank(body) then
      self.tail = false
    else
      return true, true
    end
  end

  local req = self.req
  if not req then return false, false end

  local s = step(req, body)
  if s == "skip" then return false, false end
  req.lines[#req.lines + 1] = body
  if s == "end" then
    self.tail = true
    self:finish("ok")
  end
  return true, not hasPrompt
end

return M
