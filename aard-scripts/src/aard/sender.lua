-- aard.sender: the allowlist of game commands this package may send.
-- Lua 5.1, no Mudlet APIs.
--
-- SESSION A IS READ-ONLY. The only commands are:
--   invdata, invdata <digits id>, eqdata, keyring data, invmon
-- (invmon only toggles whether the game prints {invmon}/{invitem} tags.)
-- Nothing that changes the character exists in this package.
--
-- The glue's gateSend() (mudlet/main.lua) is the one place that calls
-- Mudlet's send(), and it refuses anything M.isAllowed rejects. Every pure
-- module receives that gate as its `send` function and checks again.
-- tests/test_safety.lua fails if anything else is ever sent and checks the
-- source for stray send( calls.
local M = {}

M.ALLOWED = { "^invdata$", "^invdata %d+$", "^eqdata$", "^keyring data$", "^invmon$" }

function M.isAllowed(cmd)
  if type(cmd) ~= "string" then return false end
  for _, p in ipairs(M.ALLOWED) do
    if string.find(cmd, p) then return true end
  end
  return false
end

-- A container read: "invdata <id>" for a numeric id, else nil.
function M.containerCommand(id)
  if type(id) ~= "number" or id < 0 or id ~= math.floor(id) then return nil end
  local cmd = "invdata " .. string.format("%.0f", id)
  if not M.isAllowed(cmd) then return nil end
  return cmd
end

return M
