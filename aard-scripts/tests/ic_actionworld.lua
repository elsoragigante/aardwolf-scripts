-- Ported from aard-invclean 0.5.0 (tests/actionworld.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); nothing else changed.
-- A constructed inventory for the Session 3 action tests: one item per
-- category (and the hazards), with invdetails headers in the format of
-- fixtures 05/08. Ids are above 2^31 like the real ones. Lua 5.1.
--
--   local W = require("ic_actionworld")
--   W.ROWS            invdata row strings (top level)            W.BAG_ROWS (inside the bag)
--   W.HEADERS         { [id] = "{invheader} body" }  (no entry -> no details)
--   W.ID.ball ...     ids by short name
--   W.rules()         default rules + sellTypes { 10 } (Trash is SELL)
--   W.scan(rows)      a scan result { status, inventory, containers, keys, errors }
--   W.details()       { [id] = parsed invdetails }
--   W.ctx(opts)       { rules, lookup, refused }
--   W.invdataText(rows) / W.invdetailsText(id)   game text for the fake game
local itemdata = require("aard.itemdata")
local invdetails = require("aard.ic_invdetails")
local rulesmod = require("aard.ic_rules")

local M = {}

M.ID = {
  ball = 4100000011, skirt = 4100000012, skirt2 = 4100000013, boots = 4100000015,
  helm = 4100000016, box = 4100000017, pants = 4100000018, potion = 4100000019,
  bag = 4100000024, token = 4100000025, gem = 4100000026, orb = 4100000027,
  permit = 4100000028, ring = 4100000029, earring = 4100000031,
}
local ID = M.ID

M.ROWS = {
  "4100000011,,@Ra bright red ball@w,3,10,0,-1,-1",
  "4100000012,,a businesslike skirt,22,7,0,-1,-1",
  "4100000013,,a businesslike skirt,22,7,0,-1,-1",
  "4100000015,,@YAylorian @CAcademy @Wtraining boots@w,1,7,0,-1,-1",
  "4100000016,,a gilded helm,40,7,0,-1,-1",
  "4100000017,,a mystery box,5,6,0,-1,-1",
  "4100000019,H,@YAcademy Healing Potion@w,1,8,0,-1,-1",
  "4100000024,GH,@RVladia's @WShopping Bag@w,1,11,0,-1,-1",
  "4100000025,NK,Daily Blessing Reset Token,1,6,1,-1,-1",
  "4100000026,,a rare gem,10,6,1,-1,-1",
  "4100000027,,a held orb,10,6,0,-1,-1",
  "4100000028,,a fishing permit,10,10,0,-1,-1",
  "4100000029,,a silver ring,12,6,0,-1,-1",
  "4100000018,,suit pants,34,7,0,-1,-1",   -- no invdetails reply: last, so a deep scan timeout ends here
}
M.BAG_ROWS = { "4100000031,,a lost earring,5,6,0,-1,-1" }

M.HEADERS = {
  [ID.ball] = "4100000011|3|Trash|3|20||v3|||||||0",
  [ID.skirt] = "4100000012|22|Armor|22|20|legs|magic, anti-evil, v3||||2|||10",
  [ID.skirt2] = "4100000013|22|Armor|22|20|legs|magic, anti-evil, v3||||2|||10",
  [ID.boots] = "4100000015|1|Armor|0|1|feet|nosell, auctioned, v3||||1|||10",
  [ID.helm] = "4100000016|40|Armor|40|5|head|magic|Someone|||||||12",
  [ID.box] = "4100000017|5|Treasure|0|1||v3|||||||0",
  [ID.potion] = "4100000019|1|Potion|0|1||hum, nosell, v3|||||||0",
  [ID.bag] = "4100000024|1|Container|2000|5||glow, hum|||||||0",
  [ID.gem] = "4100000026|10|Treasure|500|1||unique, v3|||||||0",
  [ID.orb] = "4100000027|10|Treasure|100|1||held, v3|||||||0",
  [ID.ring] = "4100000029|12|Treasure|50|1||v3|||||||0",
  [ID.earring] = "4100000031|5|Treasure|20|1||v3|||||||0",
}

function M.rules()
  local r = rulesmod.defaults()
  r.sellTypes = { 10 }
  return r
end

function M.rowsOf(lines, containerId)
  local out = {}
  for _, l in ipairs(lines) do out[#out + 1] = assert(itemdata.parseLine(l, containerId), l) end
  return out
end

function M.scan(rows, bagRows)
  local inv = M.rowsOf(rows or M.ROWS)
  local containers = {}
  for _, item in ipairs(inv) do
    if item.id == ID.bag then
      containers[#containers + 1] = { item = item, status = "ok",
        items = M.rowsOf(bagRows or M.BAG_ROWS, ID.bag) }
    end
  end
  return { status = "ok", inventory = inv, containers = containers, keys = {}, errors = {} }
end

function M.details()
  local d = {}
  for id, h in pairs(M.HEADERS) do
    local parsed = invdetails.parseBlock({ "{invheader}" .. h })
    -- the cache's slim copy carries flagSet; parseBlock gives it too
    d[id] = parsed
  end
  return d
end

function M.ctx(opts)
  opts = opts or {}
  local d = opts.details or M.details()
  return { rules = opts.rules or M.rules(), marks = opts.marks,
    lookup = function(item) return d[item.id] end }
end

function M.row(scanResult, id)
  for _, item in ipairs(scanResult.inventory) do
    if item.id == id then return item end
  end
  return nil
end

-- Game text.
function M.invdataText(rows, containerId)
  local out = { containerId and ("{invdata " .. string.format("%.0f", containerId) .. "}") or "{invdata}" }
  for _, r in ipairs(rows) do out[#out + 1] = r end
  out[#out + 1] = "{/invdata}"
  return table.concat(out, "\n")
end

function M.invdetailsText(id)
  local h = M.HEADERS[id]
  if not h then return nil end
  return "{invdetails}\n{invheader}" .. h .. "\n{/invdetails}"
end

return M
