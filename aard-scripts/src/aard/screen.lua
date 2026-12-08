-- aard.screen: what to do with an incoming line on screen. Lua 5.1, no Mudlet
-- APIs: the glue carries out the decision. Adapted from aard-invclean.
--
--   local d = screen.decide(line, {
--     consumed = true,      -- the capture engine took the line
--     hide = false,         -- and said it may be removed (never with a prompt)
--     tags = { "{invmon}6,1,2,-1" },  -- invmon/invitem tag texts found on the line
--     ownReply = false,     -- the line is the reply to our own invmon toggle
--     busy = true,          -- a read job or toggle is waiting: hide bare prompts
--     debug = false,        -- show everything
--     promptPattern = p,
--   })
-- d = { action = "keep" | "delete" | "strip", texts = { ... } }
--   delete : remove the whole line: only when the line holds nothing but
--            what is ours (a captured row, tags, our toggle reply) and no
--            prompt, or a bare prompt while busy
--   strip  : cut `texts` out of the line and keep the rest (the prompt, or
--            other text sharing the line with a tag)
-- A line with any other text is never deleted.
local prompt = require("aard.prompt")
local util = require("aard.util")
local toggle = require("aard.toggle")

local M = {}

-- A capture tag and nothing else: {keyring}, {/invdata}, {invdata 3887193971}.
function M.isBlockTag(s)
  return string.find(s, "^{/?[%a_]+}$") ~= nil
    or string.find(s, "^{[%a_]+ %d+}$") ~= nil
end

-- The first line of one of eqcheck's captured replies (wearable's column
-- header, a compare table's "Comparing worn '...'" line). In Mudlet it often
-- arrives on the previous prompt's line, like a block tag.
function M.isHeader(s)
  return string.find(s, "^Num%s+Keyword%s") ~= nil
    or string.find(s, "^Comparing worn '") ~= nil
end

-- The line with every text in `texts` removed once (plain find).
local function without(line, texts)
  for _, t in ipairs(texts) do
    local s, e = string.find(line, t, 1, true)
    if s then line = string.sub(line, 1, s - 1) .. string.sub(line, e + 1) end
  end
  return line
end

function M.decide(line, opts)
  opts = opts or {}
  local keep = { action = "keep", texts = {} }
  if opts.debug then return keep end
  line = tostring(line or "")
  local body, hasPrompt = prompt.strip(line, opts.promptPattern)
  local tags = opts.tags or {}

  if #tags > 0 then
    local rest = util.trim(without(body, tags))
    if rest == "" and not hasPrompt then return { action = "delete", texts = {} } end
    return { action = "strip", texts = util.copyList(tags) }
  end

  if opts.consumed then
    if not hasPrompt and opts.hide then return { action = "delete", texts = {} } end
    local b = util.trim(body)
    if hasPrompt and opts.busy and M.isHeader(b) then
      -- "[...] > Num Keyword ...": our own reply's header on the prompt's
      -- line (seen in Mudlet, 0.2.0): the line goes while our read runs.
      return { action = "delete", texts = {} }
    end
    if hasPrompt and M.isBlockTag(b) then
      -- "[...] > {eqdata}": during our own read the prompt is as much noise
      -- as a bare prompt (seen in Mudlet: one leftover prompt per read).
      if opts.busy then return { action = "delete", texts = {} } end
      return { action = "strip", texts = { b } }
    end
    return keep
  end

  -- Our own toggle reply, and only the exact reply text.
  if opts.ownReply and not hasPrompt and toggle.replyState(body) then
    return { action = "delete", texts = {} }
  end

  if hasPrompt and util.trim(body) == "" and opts.busy then
    return { action = "delete", texts = {} }
  end
  return keep
end

return M
