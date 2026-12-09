-- Ported from aard-invclean 0.5.0 (tests/fixturedata.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); nothing else changed.
-- Shared fixture data for the Session 2 tests: invdata rows and parsed
-- invdetails, both from the real captures. Lua 5.1.
local T = require("testlib")
local itemdata = require("aard.itemdata")
local invdetails = require("aard.ic_invdetails")

local M = {}

local function rows(fixture, kind, containerId)
  local block = itemdata.find(itemdata.parse(T.fixture(fixture)), kind, containerId)
  return assert(block, fixture .. ": no " .. kind .. " block").items
end

M.inv04 = rows("04_post_hunt_listing.txt", "invdata")
M.inv07 = rows("07_unkept_and_boots_refusal.txt", "invdata")
M.keys01 = rows("01_batch_listing.txt", "keyring")
M.bag02 = rows("02_batch_details.txt", "invdata", 3887193971)

-- Parsed invdetails by id from fixtures 02, 05 and 08.
M.details = {}
for _, f in ipairs({ "02_batch_details.txt", "05_loot_invdetails.txt", "08_boots_disposal.txt" }) do
  for _, d in ipairs(invdetails.parse(T.fixture(f)).items) do
    M.details[d.id] = d
  end
end

function M.row(list, id)
  for _, item in ipairs(list) do
    if item.id == id then return item end
  end
  error("no row " .. tostring(id))
end

-- A copy of a row with some fields replaced.
function M.with(item, changes)
  local out = {}
  for k, v in pairs(item) do out[k] = v end
  for k, v in pairs(changes) do out[k] = v end
  return out
end

-- The {invdetails} blocks of a fixture as separate texts, by id.
function M.blocks(fixture)
  local util = require("aard.ic_util")
  local out, current = {}, nil
  for _, line in ipairs(util.toLines(T.fixture(fixture))) do
    local body = util.trim((util.stripPrompt(line)))
    if body == "{invdetails}" then
      current = { "{invdetails}" }
    elseif current then
      current[#current + 1] = body
      if body == "{/invdetails}" then
        local id = tonumber(string.match(current[2] or "", "^{invheader}(%d+)|"))
        out[id] = table.concat(current, "\n")
        current = nil
      end
    end
  end
  return out
end

-- Ids in fixture 04 (the post-hunt listing).
M.ID = {
  ball = 4001813723, skirt = 4001833296, briefcase = 4001833299, jacket = 4001829148,
  dressShoes = 4001829150, blouse = 4001833298, pants = 4001829149,
  campaignToken = 3997374231, resetToken = 3997374230, griffon = 3984231587,
  canoe = 3889210617, food = 3935674519, food2 = 3935694769, bag = 3887193971,
  lotus = 3887164454, lotus2 = 3887164453, refresh = 3887164451,
  healing = 3887164450, healing2 = 3887164449,
  boots = 3887166067, key = 3992813839,
}

-- The 16 loot items of fixture 04 (12 armor ... plus the ball).
M.LOOT = {
  4001813723, 4001833296, 4001833297, 4001833298, 4001833299, 4001829148, 4001829149,
  4001829150, 4001829151, 4001829152, 4001829153, 4001829154, 4001915200, 4001915201,
  4001915202, 4001915203,
}

return M
