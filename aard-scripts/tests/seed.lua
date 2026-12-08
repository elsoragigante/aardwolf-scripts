-- A world seeded from the real container_01 capture. Lua 5.1.
--
-- invdata         : container_01's final {invdata} (15 items), with ONE
--                   synthetic change: the potion 3887164451 is "H" instead of
--                   "KH", because the capture's `unkeep` came after that
--                   invdata (invmon was off then), and invmon_01 starts there.
-- invdata <bag>   : container_01's {invdata 3887193971} without the potion
--                   (it was taken out before the final invdata).
-- eqdata          : synthetic: the make-shift shield 4000542723 worn as a
--                   shield (wear-loc 23), as invmon_01 shows it.
-- invdata <parts bag 4001805053>: synthetic, empty (never captured).
-- keyring data    : synthetic: one key with a timer.
local T = require("testlib")
local util = require("aard.util")
local world = require("world")

local M = {}

M.BAG = 3887193971
M.POTION = 3887164451
M.SHIELD = 4000542723
M.KEY = 4000542722
M.PARTSBAG = 4001805053

function M.responses()
  local text = T.fixture("container_01_keep_survives_put_get.txt")
  local top = world.extract(text, "{invdata}", "{/invdata}")
  top = string.gsub(top, "3887164451,KH,", "3887164451,H,", 1)
  local bag = world.extract(text, "{invdata 3887193971}", "{/invdata}")
  local bagLines = {}
  for _, l in ipairs(util.toLines(bag)) do
    if not string.find(l, "^3887164451,") then bagLines[#bagLines + 1] = l end
  end
  return {
    ["invdata"] = top .. "\n\n" .. world.PROMPT,
    ["invdata 3887193971"] = table.concat(bagLines, "\n") .. "\n\n" .. world.PROMPT,
    ["invdata 4001805053"] = "{invdata 4001805053}\n{/invdata}\n\n" .. world.PROMPT,
    ["eqdata"] = "{eqdata}\n4000542723,,a make-shift shield,1,7,0,23,-1\n{/eqdata}\n\n" .. world.PROMPT,
    ["keyring data"] = "{keyring}\n4000542722,,a small golden key,1,13,0,-1,1194215\n{/keyring}\n\n" .. world.PROMPT,
  }
end

-- A world whose model is seeded (invmon left alone: autoInvmon off).
function M.world(opts)
  opts = opts or {}
  local cfg = { autoInvmon = false }
  for k, v in pairs(opts.config or {}) do cfg[k] = v end
  local w = world.new{ responses = opts.responses or M.responses(), config = cfg, others = opts.others }
  if opts.seed ~= false then
    local ok
    w.engine:scan(function(r) ok = r end)
    w:run()
    assert(ok, "seeding failed")
    w.sent = {}
    w.screen = {}
  end
  return w
end

return M
