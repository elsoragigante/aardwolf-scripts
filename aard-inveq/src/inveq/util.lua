-- inveq.util: small text helpers shared by the parsers. Lua 5.1, no Mudlet APIs.
local M = {}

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
  return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- Split on a single literal character, keeping empty fields.
-- split("a||b", "|") -> {"a", "", "b"}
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

-- Lines strictly between the first openTag line and the next closeTag line,
-- for every such block. Returns an array of blocks (each an array of lines).
function M.blocks(lines, openTag, closeTag)
  local result, current = {}, nil
  for i = 1, #lines do
    local line = M.trim(lines[i])
    if line == openTag then
      current = {}
    elseif line == closeTag then
      if current then
        result[#result + 1] = current
      end
      current = nil
    elseif current then
      current[#current + 1] = lines[i]
    end
  end
  return result
end

return M
