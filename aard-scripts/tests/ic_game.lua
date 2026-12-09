-- A fake game for the new Session C invclean tests: tests/ic_actionworld.lua's
-- inventory (one item per category), the by-id commands change it, and the
-- package (tests/icglue.lua) runs on it. Lua 5.1.
--
--   local G = require("ic_game")
--   local fm, world, home = G.fresh(name, { invmon = "on"|"off", config = "...", tags = false })
--   world.rows / world.bagRows      current row strings (top level / in the bag)
--   world.reply[cmd] = text|fn      override one reply
--   world.setFlags(idstr, flags), world.remove(idstr), world.has(idstr)
--   world.putInBag(idstr)           moves the row into the bag (no tag: call G.tag)
--   G.prepare(fm, batch)            `invclean <batch>` and wait for the list
--   G.mutating(fm), G.reads(fm)
--
-- Replies are synthetic in the text format of aard-invclean's fixtures
-- 06/07/08/11/13/14; the tags with invmon on are synthetic too (icglue.lua).
local T = require("testlib")
local IG = require("icglue")
local W = require("ic_actionworld")
local itemdata = require("aard.itemdata")

local M = {}

M.PROMPT = IG.PROMPT
M.KEEPER = "Master Weaponsmith Xena"
M.GOD = "The Foundation"
M.ID = W.ID

function M.newWorld()
  local world = { rows = {}, bagRows = {}, reply = {}, gold = 0, refuse = {} }
  for _, r in ipairs(W.ROWS) do world.rows[#world.rows + 1] = r end
  for _, r in ipairs(W.BAG_ROWS) do world.bagRows[#world.bagRows + 1] = r end
  local function find(list, idstr)
    for i, r in ipairs(list) do
      if string.sub(r, 1, #idstr + 1) == idstr .. "," then return i, itemdata.parseLine(r) end
    end
  end
  function world.remove(idstr)
    local i = find(world.rows, idstr)
    if i then return table.remove(world.rows, i) end
  end
  function world.has(idstr) return find(world.rows, idstr) ~= nil end
  function world.setFlags(idstr, flags)
    local i = find(world.rows, idstr)
    world.rows[i] = (string.gsub(world.rows[i], "^(%d+),[^,]*,", "%1," .. flags .. ",", 1))
  end
  function world.putInBag(idstr)
    local r = world.remove(idstr)
    world.bagRows[#world.bagRows + 1] = r
  end
  local P = M.PROMPT
  world.default = function(cmd)
    if cmd == "invdata" then return W.invdataText(world.rows) .. "\n" .. P end
    if cmd == "keyring data" then return "{keyring}\n{/keyring}\n" .. P end
    if cmd == "invdata 4100000024" then return W.invdataText(world.bagRows, W.ID.bag) .. "\n" .. P end
    local verb, idstr = string.match(cmd, "^(%l+) (%d+)$")
    if verb == "invdetails" then
      local text = W.invdetailsText(tonumber(idstr))
      return text and (P .. text .. "\n" .. P) or nil
    end
    if verb == "sacrifice" then
      local item = world.floor
      if not item or string.format("%.0f", item.id) ~= idstr then return "You don't see that here.\n" .. P end
      world.floor = nil
      return P .. M.GOD .. " is not impressed with " .. item.name .. ".\n" .. P
    end
    local _, item = find(world.rows, idstr or "")
    if not item then return "You don't seem to have that.\n" .. P end
    if verb == "sell" then
      if world.refuse[idstr] then
        return P .. M.KEEPER .. " is not interested in " .. item.name .. ".\n\n" .. P
      end
      world.remove(idstr)
      local gold = math.max(1, math.floor(item.level / 2))
      world.gold = world.gold + gold
      return "You sell " .. item.name .. " to " .. M.KEEPER .. " for " .. gold .. " gold.\n\n" .. P
    elseif verb == "keep" then
      world.setFlags(idstr, "K")
      return "Keep status added to " .. item.name .. ".\n**NOTE: This is NOT the same as a 'keepflag' which is a trivia point\n        option that makes an item not count towards your item limit.\n\n" .. P
    elseif verb == "drop" then
      world.remove(idstr)
      world.floor = item
      return "You drop " .. item.name .. ".\n\n" .. P
    end
    return "Huh?\n" .. P
  end
  world.respond = function(cmd)
    local over = world.reply[cmd]
    if type(over) == "function" then return over(cmd) end
    if over then return over end
    return world.default(cmd)
  end
  return world
end

function M.fresh(name, opts)
  opts = opts or {}
  local world = M.newWorld()
  local fm, h = IG.fresh("g-" .. name, {
    respond = function(cmd) return world.respond(cmd) end,
    rows = opts.tags ~= false and function() return world.rows end or nil,
    invmon = opts.invmon, config = opts.config, files = opts.files, settle = opts.settle,
    latency = opts.latency, globals = opts.globals,
  })
  return fm, world, h
end

function M.prepare(fm, batch)
  fm:input("invclean " .. batch)
  fm:run()
end

function M.mutating(fm)
  local list = {}
  for _, cmd in ipairs(fm.sent) do
    if string.find(cmd, "^sell ") or string.find(cmd, "^keep ") or string.find(cmd, "^drop ")
      or string.find(cmd, "^sacrifice ") then list[#list + 1] = cmd end
  end
  return list
end

-- An {invmon} / {invitem} tag line as the game would print it (synthetic).
function M.tag(fm, text)
  fm:line(text)
end

M.out, M.has, M.readFile = IG.out, IG.has, IG.readFile

return M
