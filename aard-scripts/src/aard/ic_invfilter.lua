-- aard.ic_invfilter (ported from aard-invclean 0.5.0, invclean.invfilter): parse the output of `inv filter <arg>` (and lists in
-- the same style: `inv`, `keyring list`, `look in <bag>`). Lua 5.1, no Mudlet
-- APIs. Parse only in Session 1.
--
-- Rows:
--   "( 2) (K) (Hum) Academy Healing Potion (1)"   count 2
--   "     (Glow) (Hum) Vladia's Shopping Bag (1)" count 1
-- Known prefixes, removed from the name and kept in `tags`:
--   (K) (Glow) (Hum) (Nolocate) (Invis) (Magic)
-- Other parenthesised text is part of the name: "(!(Griffon's Blood)!)".
--
--   invfilter.parseRow(line) -> { count, name, level, kept, tags } or nil
--   invfilter.parse(input) -> {
--     status  = "ok" | "empty" | "error",
--     rows    = { row, ... },
--     keyring = N or nil     -- from "( N) ** Items on Keyring **" (not a row)
--     error   = text         -- "That is not a valid inventory filter argument..."
--     notes   = { ... },
--   }
local util = require("aard.ic_util")

local M = {}

M.KNOWN_TAGS = { K = true, Glow = true, Hum = true, Nolocate = true, Invis = true, Magic = true }
M.EMPTY = "No items found with those filter options."
M.INVALID_PREFIX = "That is not a valid inventory filter argument"

local function stripTags(s)
  local tags = {}
  while true do
    local tag, rest = string.match(s, "^%((%a+)%) (.*)$")
    if tag and M.KNOWN_TAGS[tag] then
      tags[#tags + 1] = tag
      s = rest
    else
      return tags, s
    end
  end
end

function M.isKeyringLine(line)
  local n = string.match(util.trim((util.stripPrompt(line or ""))), "^%(%s*(%d+)%) %*%* Items on Keyring %*%*$")
  return tonumber(n)
end

function M.parseRow(line)
  if type(line) ~= "string" then return nil end
  local s = util.stripPrompt(line)
  if M.isKeyringLine(s) then return nil end
  local count, rest = string.match(s, "^%(%s*(%d+)%) (.+)$")
  if not count then
    rest = string.match(s, "^     (%S.*)$")
    if not rest then return nil end
    count = 1
  end
  local text, level = string.match(rest, "^(.-)%s*%((%d+)%)%s*$")
  if not text or text == "" then return nil end
  local tags, name = stripTags(text)
  local kept = false
  for _, t in ipairs(tags) do if t == "K" then kept = true end end
  return { count = tonumber(count), name = name, level = tonumber(level), kept = kept, tags = tags }
end

function M.parse(input)
  local result = { status = "ok", rows = {}, notes = {} }
  local ok, err = pcall(function()
    for _, line in ipairs(util.toLines(input)) do
      local s = util.trim((util.stripPrompt(line)))
      local keyring = M.isKeyringLine(line)
      if keyring then
        result.keyring = keyring
      elseif s == M.EMPTY then
        result.empty = true
      elseif string.sub(s, 1, #M.INVALID_PREFIX) == M.INVALID_PREFIX then
        result.error = s
      else
        local row = M.parseRow(line)
        if row then result.rows[#result.rows + 1] = row end
      end
    end
  end)
  if not ok then result.notes[#result.notes + 1] = "error: " .. tostring(err) end
  if result.error then
    result.status = "error"
  elseif result.empty and #result.rows == 0 then
    result.status = "empty"
  end
  return result
end

return M
