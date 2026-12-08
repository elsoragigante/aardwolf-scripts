-- aard.util: small text helpers. Lua 5.1, no Mudlet APIs.
-- toLines, trim and splitPlain are copied from aard-invclean (invclean.util).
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

-- Lines strictly between the first openTag line and the next closeTag line,
-- for every such block. Returns an array of blocks (each an array of lines).
-- Copied from aard-inveq (inveq.util.blocks).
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

-- Object ids exceed 2^31: always format them with %.0f, never %d.
function M.idString(id)
  if type(id) ~= "number" then return tostring(id) end
  return string.format("%.0f", id)
end

-- Shallow copy of a list.
function M.copyList(t)
  local out = {}
  for i = 1, #(t or {}) do out[i] = t[i] end
  return out
end

-- "1h 02m", "45s", "3d 04h" for a number of seconds.
function M.duration(sec)
  sec = math.floor(tonumber(sec) or 0)
  if sec < 0 then sec = 0 end
  if sec < 60 then return sec .. "s" end
  if sec < 3600 then return string.format("%dm %02ds", math.floor(sec / 60), sec % 60) end
  if sec < 86400 then
    return string.format("%dh %02dm", math.floor(sec / 3600), math.floor(sec % 3600 / 60))
  end
  return string.format("%dd %02dh", math.floor(sec / 86400), math.floor(sec % 86400 / 3600))
end

return M
