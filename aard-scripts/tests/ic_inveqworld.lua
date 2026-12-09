-- Ported from aard-invclean 0.5.0 (tests/inveqworld.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); nothing else changed.
-- Test world for the aard-inveq hook (0.5.0). Lua 5.1.
--
-- The inventory is fixture 04's invdata rows plus the three long swords of
-- fixture 15 (the user's eqcheck: candidates for the empty `second` slot).
-- invdetails: fixture 05's real blocks where they exist, otherwise a
-- synthetic header in the same format (the swords: Weapon, wield, score 24).
--
--   local IW = require("ic_inveqworld")
--   IW.SWORDS                    { 4002259091, 4001808540, 4002362004 }
--   IW.fixture15()               -> { second = {ids...}, unchecked = {"above"} } parsed from fixture 15
--   IW.apiResult()               -> what inveq.api.getCandidates returns for fixture 15
--   IW.stubApi(mode)             -> a fake inveq.api; mode: "ok" (answers at once), "defer"
--                                   (api.answer() later), "never", "error" (throws), "fail"
--                                   (ok=false, error "busy"), "v2" (version 2)
--   IW.scan() / IW.ctx(opts)     -> scan result and ctx for the pure modules
--   IW.fresh(name, opts)         -> fm, world: the package script on a fake game
local T = require("testlib")
local itemdata = require("aard.itemdata")
local invdetails = require("aard.ic_invdetails")
local rulesmod = require("aard.ic_rules")
local util = require("aard.ic_util")
local FD = require("ic_fixturedata")
local mock = require("ic_mock")

local M = {}

M.PROMPT = mock.PROMPT
M.LEVEL = 28   -- the user's character (fixtures/README.md)
M.SWORDS = { 4002259091, 4001808540, 4002362004 }
M.SWORD_ROWS = {
  "4002259091,,a long sword,8,5,0,-1,-1",
  "4001808540,,a long sword,10,5,0,-1,-1",
  "4002362004,,a long sword,10,5,0,-1,-1",
}
M.BAG = 3887193971
M.KEEPER = "Master Weaponsmith Xena"

-- Fixture 15, read the way a person reads it: the ids under "second" and
-- the slots after "Not checked:".
function M.fixture15()
  local out = { second = {}, unchecked = {} }
  local inSecond = false
  for _, line in ipairs(util.toLines(T.fixture("15_eqcheck_example.txt"))) do
    if string.find(line, "^  second ") then
      inSecond = true
    elseif string.find(line, "^%s?%S") or string.find(line, "^  %S") then
      inSecond = false
      local slots = string.match(line, "^Not checked: ([%w, ]+) %(")
      if slots then
        for s in string.gmatch(slots, "%w+") do out.unchecked[#out.unchecked + 1] = s end
      end
    elseif inSecond then
      for id in string.gmatch(line, "%d%d%d%d%d%d%d%d%d%d+") do out.second[#out.second + 1] = tonumber(id) end
    end
  end
  return out
end

function M.apiResult()
  local f = M.fixture15()
  local levels = { [4002259091] = 8, [4001808540] = 10, [4002362004] = 10 }
  local empty = {}
  for _, id in ipairs(f.second) do
    empty[#empty + 1] = { id = id, slot = "second", slots = { "second" }, score = 24,
      name = "a long sword", level = levels[id] }
  end
  return { ok = true, upgrades = {}, emptySlot = empty, unchecked = f.unchecked, warnings = {}, time = 1765000000 }
end

-- result: optional table returned instead of M.apiResult() (mode "ok").
function M.stubApi(mode, result)
  mode = mode or "ok"
  local api = { version = mode == "v2" and 2 or 1, calls = 0, busy = false }
  function api.isBusy() return api.busy end
  function api.getCandidates(opts, cb)
    api.calls = api.calls + 1
    api.lastOpts = opts
    if mode == "error" then error("boom in inveq") end
    if mode == "fail" then
      cb({ ok = false, error = "busy", upgrades = {}, emptySlot = {}, unchecked = {} })
      return true
    end
    if mode == "defer" then
      api.answer = function(r) cb(r or M.apiResult()) end
      return true
    end
    if mode == "never" then return true end
    cb(result or M.apiResult())
    return true
  end
  return api
end

-- invdata rows of fixture 04 (raw text) plus the swords.
function M.rowStrings()
  local rows, inBlock = {}, false
  for _, line in ipairs(util.toLines(T.fixture("04_post_hunt_listing.txt"))) do
    local body = util.trim((util.stripPrompt(line)))
    if body == "{invdata}" and not inBlock and #rows == 0 then
      inBlock = true
    elseif body == "{/invdata}" and inBlock then
      break
    elseif inBlock then
      rows[#rows + 1] = body
    end
  end
  for _, r in ipairs(M.SWORD_ROWS) do rows[#rows + 1] = r end
  return rows
end

function M.synthHeader(item)
  local id = string.format("%.0f", item.id)
  if item.type == 5 then
    return string.format("%s|%d|Weapon|%d|10|wield|magic, v3||||2|||24", id, item.level, item.level * 3)
  end
  return string.format("%s|%d|%s|%d|20||v3|||||||10", id, item.level, itemdata.typeName(item.type), item.level)
end

M.REAL_BLOCKS = FD.blocks("05_loot_invdetails.txt")

function M.detailsText(item)
  local real = M.REAL_BLOCKS[item.id]
  if real then return real end
  return "{invdetails}\n{invheader}" .. M.synthHeader(item) .. "\n{/invdetails}"
end

function M.rules()
  local r = rulesmod.defaults()
  r.sellTypes = { 10 }
  return r
end

function M.scan()
  local inv = {}
  for _, r in ipairs(M.rowStrings()) do inv[#inv + 1] = assert(itemdata.parseLine(r), r) end
  return { status = "ok", inventory = inv, keys = {}, errors = {},
    containers = { { item = FD.row(inv, M.BAG), status = "ok", items = FD.bag02 } } }
end

function M.details()
  local d = {}
  for _, item in ipairs(M.scan().inventory) do
    d[item.id] = FD.details[item.id] or invdetails.parseBlock({ "{invheader}" .. M.synthHeader(item) })
  end
  return d
end

-- opts.candidates: gear info byId (invclean.gear.convert(...).byId)
function M.ctx(opts)
  opts = opts or {}
  local d = M.details()
  return { rules = M.rules(), marks = opts.marks, candidates = opts.candidates,
    lookup = function(item) return d[item.id] end }
end

---------------------------------------------------------------------------
-- The package script on a fake game holding this inventory.

function M.home(name)
  local h = T.root .. "/build/test-inveq-" .. name
  os.execute('rm -rf "' .. h .. '" && mkdir -p "' .. h .. '/aard-invclean-data"')
  local f = assert(io.open(h .. "/aard-invclean-data/rules.lua", "w"))
  f:write("return { sellTypes = { 10 } }\n")
  f:close()
  return h
end

function M.newWorld()
  local world = { rows = M.rowStrings() }
  local function find(idstr)
    for i, r in ipairs(world.rows) do
      if string.sub(r, 1, #idstr + 1) == idstr .. "," then return i, itemdata.parseLine(r) end
    end
  end
  function world.has(id)
    return find(string.format("%.0f", id)) ~= nil
  end
  world.respond = function(cmd)
    local P = M.PROMPT
    if cmd == "invdata" then
      return "{invdata}\n" .. table.concat(world.rows, "\n") .. "\n{/invdata}\n" .. P
    end
    if cmd == "keyring data" then return "{keyring}\n{/keyring}\n" .. P end
    if cmd == "invdata " .. string.format("%.0f", M.BAG) then
      return "{invdata " .. string.format("%.0f", M.BAG) .. "}\n{/invdata}\n" .. P
    end
    local verb, idstr = string.match(cmd, "^(%l+) (%d+)$")
    local i, item = find(idstr or "")
    if verb == "invdetails" then
      if not item then return nil end
      return P .. M.detailsText(item) .. "\n" .. P
    end
    if not item then return "You don't seem to have that.\n" .. P end
    if verb == "sell" then
      table.remove(world.rows, i)
      return "You sell " .. item.name .. " to " .. M.KEEPER .. " for 5 gold.\n\n" .. P
    elseif verb == "keep" then
      world.rows[i] = (string.gsub(world.rows[i], "^(%d+),[^,]*,", "%1,K,", 1))
      return "Keep status added to " .. item.name .. ".\n**NOTE: This is NOT the same as a 'keepflag' which is a trivia point\n"
        .. "        option that makes an item not count towards your item limit.\n\n" .. P
    end
    return "Huh?\n" .. P
  end
  return world
end

-- opts.api: a stub inveq.api to publish as the `inveq` global (nil: not installed).
function M.fresh(name, opts)
  opts = opts or {}
  local packager = require("packager")
  local fakemudlet = require("fakemudlet")
  local world = M.newWorld()
  local responses = setmetatable({}, { __index = function() return world.respond end })
  local fm = fakemudlet.new{ home = M.home(name), responses = responses }
  if opts.api then fm.env.inveq = { api = opts.api } end
  fm:load(packager.script(T.root, "test"))
  fm.env.invclean.config.deepMax = 100
  fm:gmcpStatus(M.LEVEL)
  return fm, world
end

function M.out(fm) return table.concat(fm.echoed) end
function M.has(fm, text) return string.find(M.out(fm), text, 1, true) ~= nil end
function M.count(fm, text)
  local n, from = 0, 1
  local s = M.out(fm)
  while true do
    local a, b = string.find(s, text, from, true)
    if not a then return n end
    n, from = n + 1, b + 1
  end
end

function M.mutating(fm)
  local list = {}
  for _, cmd in ipairs(fm.sent) do
    if string.find(cmd, "^sell ") or string.find(cmd, "^keep ") or string.find(cmd, "^drop ")
      or string.find(cmd, "^sacrifice ") then list[#list + 1] = cmd end
  end
  return list
end

return M
