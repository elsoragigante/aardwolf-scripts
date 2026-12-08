-- inveq.screen: what to do with an incoming line on screen while the package
-- is busy. Lua 5.1, no Mudlet APIs: the glue carries out the decision.
--
--   local action, text = screen.decide(line, {
--     consumed = true,    -- the capture machine took the line (scan.feed)
--     hide = false,       -- and said it may be removed (never with a prompt)
--     busy = true,        -- a scan, deep lookup or recording is running
--     debug = false,      -- inveq debug on: show everything
--     promptPattern = config.promptPattern,
--   })
--
-- action:
--   "keep"    leave the line alone
--   "delete"  remove the whole line (only a captured line without a prompt,
--             or a bare prompt while busy)
--   "strip"   remove `text` from the line and keep the rest: a capture tag
--             such as {eqdata} that shares the prompt's line
-- A line with any other text besides the prompt (a "You have nothing worn"
-- reply, a tell) is never deleted and never edited.
local M = {}

M.DEFAULT_PROMPT = "^%[%d+/%d+hp .-%] >"

-- A line that is a capture tag and nothing else: {eqdata}, {/invdata}.
function M.isTag(s)
  return string.find(s, "^{/?[%a_]+}$") ~= nil
end

function M.decide(line, opts)
  opts = opts or {}
  if opts.debug then return "keep" end
  line = tostring(line or "")
  local s, e = string.find(line, opts.promptPattern or M.DEFAULT_PROMPT)
  if not s then
    if opts.consumed and opts.hide then return "delete" end
    return "keep"
  end
  local rest = string.sub(line, e + 1)
  local body = string.match(rest, "^%s*(.-)%s*$")
  if body == "" then
    -- A bare prompt: noise while the package sends commands.
    if opts.busy then return "delete" end
    return "keep"
  end
  if opts.consumed and M.isTag(body) then
    return "strip", body
  end
  return "keep"
end

return M
