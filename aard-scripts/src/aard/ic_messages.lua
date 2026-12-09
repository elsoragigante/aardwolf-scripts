-- aard.ic_messages (ported from aard-invclean 0.5.0, invclean.messages): recognise single game messages about keeping, selling,
-- dropping and sacrificing. Lua 5.1, no Mudlet APIs. Parse only: Session 1
-- never sends any of these commands (later sessions will verify results).
--
-- Each function takes one line (a leading prompt is ignored) and returns a
-- table or nil. Counts default to 1; "2 * name" gives count 2.
--   keepAdded("Keep status added to 2 * Master of Riddles.")
--     -> { kind = "keep", count = 2, name = "Master of Riddles" }
--   sold("You sell 3 * a smart blouse to Master Weaponsmith Xena for 33 gold.")
--     -> { kind = "sold", count = 3, name, keeper, gold = 33 }
--   valueQuote("Xena tells you 'I would pay around 11 gold coins for a skirt.'")
--     -> { kind = "value", keeper, gold = 11, name }
--   notInterested("Xena is not interested in Aylorian Academy training boots.")
--     -> { kind = "notInterested", keeper, name }
--   dropped("You drop Aylorian Academy training boots.")
--     -> { kind = "drop", count = 1, name }
--   notImpressed("The Foundation is not impressed with Aylorian ... boots.")
--     -> { kind = "notImpressed", god, name }   (the god's name varies)
--   sacrificed("The Foundation gives you 6 gold coins for a bright orange suit.")
--     -> { kind = "sacrificed", god, gold = 6, name }   (rewarded sacrifice, fixtures 12/13)
--   crumbled("Some Bellybutton lint crumbles into dust.")
--     -> { kind = "crumbled", name }   (an item destroyed on being dropped, fixture 12)
--   parse(line) -> the first of the above that matches, or nil
local util = require("aard.ic_util")

local M = {}

local function body(line)
  if type(line) ~= "string" then return nil end
  return util.trim((util.stripPrompt(line)))
end

-- "2 * name" -> 2, "name"; "name" -> 1, "name".
local function counted(s)
  local n, rest = string.match(s, "^(%d+) %* (.+)$")
  if n then return tonumber(n), rest end
  return 1, s
end

function M.keepAdded(line)
  local s = body(line)
  if not s then return nil end
  local what = string.match(s, "^Keep status added to (.+)%.$")
  if not what then return nil end
  local count, name = counted(what)
  return { kind = "keep", count = count, name = name }
end

-- The name is matched greedily up to the LAST " to ", so an item name that
-- contains " to " survives; a shopkeeper name containing " to " would not.
function M.sold(line)
  local s = body(line)
  if not s then return nil end
  local what, keeper, gold = string.match(s, "^You sell (.+) to (.-) for ([%d,]+) gold%.$")
  if not what then return nil end
  local count, name = counted(what)
  return { kind = "sold", count = count, name = name, keeper = keeper, gold = util.number(gold) }
end

function M.valueQuote(line)
  local s = body(line)
  if not s then return nil end
  local keeper, gold, name = string.match(s,
    "^(.-) tells you 'I would pay around ([%d,]+) gold coins? for (.+)%.'$")
  if not keeper then return nil end
  return { kind = "value", keeper = keeper, gold = util.number(gold), name = name }
end

function M.notInterested(line)
  local s = body(line)
  if not s then return nil end
  local keeper, name = string.match(s, "^(.-) is not interested in (.+)%.$")
  if not keeper or keeper == "" then return nil end
  return { kind = "notInterested", keeper = keeper, name = name }
end

function M.dropped(line)
  local s = body(line)
  if not s then return nil end
  local what = string.match(s, "^You drop (.+)%.$")
  if not what then return nil end
  local count, name = counted(what)
  return { kind = "drop", count = count, name = name }
end

function M.notImpressed(line)
  local s = body(line)
  if not s then return nil end
  local god, name = string.match(s, "^(.-) is not impressed with (.+)%.$")
  if not god or god == "" then return nil end
  return { kind = "notImpressed", god = god, name = name }
end

-- A rewarded sacrifice (fixtures 12, 13). "coin" for 1 gold is assumed
-- (as in the shop's value quote); only "coins" has been seen.
function M.sacrificed(line)
  local s = body(line)
  if not s then return nil end
  local god, gold, name = string.match(s, "^(.-) gives you ([%d,]+) gold coins? for (.+)%.$")
  if not god or god == "" then return nil end
  return { kind = "sacrificed", god = god, gold = util.number(gold), name = name }
end

-- An item that turns to dust when dropped (fixture 12, right after "You drop").
function M.crumbled(line)
  local s = body(line)
  if not s then return nil end
  local name = string.match(s, "^(.+) crumbles into dust%.$")
  if not name then return nil end
  return { kind = "crumbled", name = name }
end

-- Session C: lines that are NOT the reply to the action on `item` although
-- they may arrive in the middle of it, matched by their exact shapes from
-- real captures (aard-scripts fixtures/invmon_02_loot_pickup.txt: a kill
-- with autoloot and autosacrifice). The sacrifice shapes count only when
-- they name something else: "The Foundation gives you 13 gold coins for the
-- earth covered corpse of a lizardman hunter." is never the reply to
-- `sacrifice <id>` of another item (matched by NAME).
-- Returns a short label, or nil (the line counts as reply text).
M.UNRELATED = {
  { "kill", "^.+ is DEAD!!$" },
  { "experience", "^You receive %d+ experience points?%.$" },
  { "experience", "^You receive %d+ bonus experience points? .+%.$" },
  { "experience", "^You have %d+ daily blessing bonus experience kills? remaining%.$" },
  { "loot", "^You get [%d,]+ gold coins? from .+%.$" },
  { "loot", "^You get .+ from .*corpse.*%.$" },
}

function M.unrelated(line, item)
  local s = body(line)
  if not s or s == "" then return nil end
  local name = item and item.name
  for _, u in ipairs(M.UNRELATED) do
    if string.find(s, u[2]) then return u[1] end
  end
  local r = M.sacrificed(s) or M.notImpressed(s)
  if r and r.name ~= name then return "autosacrifice (" .. tostring(r.name) .. ")" end
  return nil
end

local ORDER = { "keepAdded", "sold", "valueQuote", "notInterested", "dropped", "notImpressed",
  "sacrificed", "crumbled" }

function M.parse(line)
  for _, fn in ipairs(ORDER) do
    local r = M[fn](line)
    if r then return r end
  end
  return nil
end

return M
