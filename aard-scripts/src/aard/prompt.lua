-- aard.prompt: recognize the game's prompt. Lua 5.1, no Mudlet APIs.
--
-- Real prompts (fixtures/invmon_01_put_get_keep_wear.txt):
--   "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "
--   "[*Daily Blessing*] [586/914hp 664/664mn 1011/1011mv 0qt 438tnl] > "
-- Any number of bonus indicators "[*...*] " may come before the prompt
-- proper; they are skipped before the pattern is applied. The pattern
-- (config.promptPattern) is anchored at the prompt proper.
--
--   prompt.find(line [, pattern]) -> lastIndex or nil   (end of the "] >")
--   prompt.has(line [, pattern])  -> bool
--   prompt.strip(line [, pattern]) -> rest, found
--       rest: the text after the prompt (one following space removed), or
--       the whole line when there is no prompt.
local M = {}

M.DEFAULT_PATTERN = "^%[%d+/%d+hp .-%] >"

-- One bonus indicator: "[*Daily Blessing*]" plus following spaces.
M.PREFIX_PATTERN = "^%[%*[^%]]-%*%]%s*"

function M.find(line, pattern)
  if type(line) ~= "string" then return nil end
  pattern = pattern or M.DEFAULT_PATTERN
  local pos = 1
  for _ = 1, 10 do
    local s, e = string.find(line, M.PREFIX_PATTERN, pos)
    if not s then break end
    pos = e + 1
  end
  local s, e = string.find(string.sub(line, pos), pattern)
  if not s then return nil end
  return pos - 1 + e
end

function M.has(line, pattern)
  return M.find(line, pattern) ~= nil
end

function M.strip(line, pattern)
  line = tostring(line or "")
  local e = M.find(line, pattern)
  if not e then return line, false end
  return (string.gsub(string.sub(line, e + 1), "^ ", "", 1)), true
end

return M
