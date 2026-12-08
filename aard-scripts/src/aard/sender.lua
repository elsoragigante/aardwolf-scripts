-- aard.sender: the allowlist of game commands this package may send, and the
-- only place their text is built. Lua 5.1, no Mudlet APIs.
--
-- READ-ONLY forms (M.ALLOWED, anything may send them through the gate):
--   invdata, invdata <digits id>, eqdata, keyring data, invmon,
--   wearable, compare <slot> wearable, invdetails <digits id>
-- The last three are exactly what aard-inveq 0.5.1 sent for eqcheck and
-- eqcheck deep (inveq.scan, inveq.deep). invmon only toggles whether the
-- game prints {invmon}/{invitem} tags.
--
-- THE ONE MUTATING FORM (M.WEAR, Session B, agreed with the user): the
-- eqcheck report's [wear] link,
--   wear <digits id>            or   wear <digits id> <slot>   (paired slots)
-- exactly what aard-inveq's link sent. It is reversible (remove), sent only
-- when the user clicks the link, and only after aard.eq.wearClick has
-- re-read the inventory (verify) and checked that the id is still carried,
-- still a candidate in the CURRENT analysis (same gearGeneration) and that
-- the character level is unchanged. The glue's gate passes it only when
-- the caller says purpose "wear" (mudlet/main.lua, gateSend).
--
-- tests/test_safety.lua fails if anything else is ever sent and checks the
-- source for stray send( calls and command-building literals.
local M = {}

M.ALLOWED = { "^invdata$", "^invdata %d+$", "^eqdata$", "^keyring data$", "^invmon$",
  "^wearable$", "^compare %l[%l%d]* wearable$", "^invdetails %d+$" }

M.WEAR = { "^wear %d+$", "^wear %d+ %l[%l%d]*$" }

local function matchesAny(cmd, list)
  if type(cmd) ~= "string" then return false end
  for _, p in ipairs(list) do
    if string.find(cmd, p) then return true end
  end
  return false
end

-- A read-only command.
function M.isAllowed(cmd)
  return matchesAny(cmd, M.ALLOWED)
end

-- The [wear] link's command (see above). Never true for anything else.
function M.isWear(cmd)
  return matchesAny(cmd, M.WEAR)
end

-- A whole positive object id as text, or nil.
local function idText(id)
  if type(id) ~= "number" or id ~= id or id < 1 or id ~= math.floor(id) or id >= 1e15 then return nil end
  return string.format("%.0f", id)
end
M.idText = idText

-- A slot keyword from the wearable table ("head", "neck1"), or nil.
local function slotText(slot)
  if type(slot) ~= "string" or not string.find(slot, "^%l[%l%d]*$") then return nil end
  return slot
end

-- A container read: "invdata <id>" for a numeric id, else nil.
function M.containerCommand(id)
  local t = idText(id)
  if not t and id == 0 then t = "0" end
  if not t then return nil end
  local cmd = "invdata " .. t
  if not M.isAllowed(cmd) then return nil end
  return cmd
end

-- "compare <slot> wearable", else nil.
function M.compareCommand(slot)
  local s = slotText(slot)
  if not s then return nil end
  local cmd = "compare " .. s .. " wearable"
  if not M.isAllowed(cmd) then return nil end
  return cmd
end

-- "invdetails <id>", else nil.
function M.invdetailsCommand(id)
  local t = idText(id)
  if not t then return nil end
  local cmd = "invdetails " .. t
  if not M.isAllowed(cmd) then return nil end
  return cmd
end

-- "wear <id>" or "wear <id> <slot>" (paired slots), else nil.
function M.wearCommand(id, slot)
  local t = idText(id)
  if not t then return nil end
  local cmd = "wear " .. t
  if slot ~= nil then
    local s = slotText(slot)
    if not s then return nil end
    cmd = cmd .. " " .. s
  end
  if not M.isWear(cmd) then return nil end
  return cmd
end

return M
