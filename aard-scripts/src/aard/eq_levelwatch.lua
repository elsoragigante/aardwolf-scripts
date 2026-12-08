-- aard.eq_levelwatch (ported from aard-inveq 0.5.1, inveq.levelwatch): notice when the character's level goes up. Lua 5.1, no
-- Mudlet APIs: the glue feeds it the GMCP level on each char.status event.
--
--   local w = levelwatch.new()
--   w:update(28)   -> nil        the first known level is only remembered
--   w:update(28)   -> nil        no change
--   w:update(29)   -> "you reached level 29, type eqcheck to look for upgrades"
--   w:reset()                    forget the level (a new connection: the next
--                                update is a login, not a level-up)
-- A lower level (remort) is remembered without a message. A non-number is
-- ignored.
local M = {}

local Watch = {}
Watch.__index = Watch

function M.new()
  return setmetatable({ level = nil }, Watch)
end

function M.message(level)
  return string.format("you reached level %d, type eqcheck to look for upgrades", level)
end

function Watch:reset()
  self.level = nil
end

-- Returns the message text (without the "[inveq] " prefix) when the level
-- went up, else nil.
function Watch:update(level)
  level = tonumber(level)
  if not level then return nil end
  local old = self.level
  self.level = level
  if old and level > old then return M.message(level) end
  return nil
end

return M
