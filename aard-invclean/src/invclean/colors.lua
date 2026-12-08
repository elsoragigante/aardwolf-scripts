-- invclean.colors: strip Aardwolf color codes from text. Lua 5.1.
--   @x<1-3 digits>  xterm 256 color (e.g. @x48, @x226, @x040)
--   @<letter>       single-letter color (e.g. @W, @w, @R, @Y)
--   @@              a literal "@"
-- Any other "@" (followed by a non-letter, or at end of string) is kept as-is.
local M = {}

function M.strip(s)
  if s == nil then return nil end
  local out = {}
  local i, n = 1, #s
  while i <= n do
    local c = string.sub(s, i, i)
    if c == "@" and i < n then
      local nx = string.sub(s, i + 1, i + 1)
      if nx == "@" then
        out[#out + 1] = "@"
        i = i + 2
      elseif nx == "x" then
        local digits = string.match(s, "^%d%d?%d?", i + 2)
        i = i + 2 + (digits and #digits or 0)
      elseif string.find(nx, "^%a$") then
        i = i + 2
      else
        out[#out + 1] = c
        i = i + 1
      end
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

return M
