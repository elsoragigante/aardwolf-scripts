-- aard.ic_util (ported from aard-invclean 0.5.0, invclean.util): small text helpers shared by the parsers. Lua 5.1, no Mudlet
-- APIs. toLines, trim and splitPlain are copied from aard-inveq (inveq.util).
local prompt = require("aard.prompt")

local M = {}

-- The game's prompt, e.g. "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > ".
M.PROMPT_PATTERN = "^%[%d+/%d+hp .-%] >"

-- Accept either a string (split on newlines) or an array of lines.
-- Trailing "\r" is removed from every line.
function M.toLines(input)
  if type(input) == "table" then
    local out = {}
    for i = 1, #input do
      out[i] = (tostring(input[i]):gsub("\r$", ""))
    end
    return out
  end
  local out = {}
  local s = tostring(input or "")
  local pos = 1
  while pos <= #s + 1 do
    local nl = string.find(s, "\n", pos, true)
    if not nl then
      if pos <= #s then
        out[#out + 1] = (string.sub(s, pos):gsub("\r$", ""))
      end
      break
    end
    out[#out + 1] = (string.sub(s, pos, nl - 1):gsub("\r$", ""))
    pos = nl + 1
  end
  return out
end

function M.trim(s)
  return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end

-- Split on a literal separator, keeping empty fields.
-- splitPlain("a||b", "|") -> {"a", "", "b"}
function M.splitPlain(s, sep)
  local out = {}
  local pos = 1
  while true do
    local at = string.find(s, sep, pos, true)
    if not at then
      out[#out + 1] = string.sub(s, pos)
      return out
    end
    out[#out + 1] = string.sub(s, pos, at - 1)
    pos = at + #sep
  end
end

-- The line with a leading prompt removed (output that shares the prompt's
-- line: "[...] > {keyring}" -> "{keyring}"). Second result: true when a
-- prompt was found. Session C: through aard.prompt, so a prompt with bonus
-- indicators ("[*Daily Blessing*] [...] > ") is recognized too.
function M.stripPrompt(line, pattern)
  return prompt.strip(line, pattern or M.PROMPT_PATTERN)
end

-- "1,234" -> 1234; nil when not a number.
function M.number(s)
  if s == nil then return nil end
  return tonumber((string.gsub(tostring(s), ",", "")))
end

return M
