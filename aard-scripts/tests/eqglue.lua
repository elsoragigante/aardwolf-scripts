-- The built package script on a fake game holding aard-inveq's recorded
-- character (tests/eqworld.lua). Lua 5.1.
--
--   local fm, home = EG.fresh(name, {
--     responses = { cmd = text or function },   -- overrides
--     offhandFree = true,                       -- eqdata without shield and held item
--     invmon = "answer" (default: the toggle answers, events on) | "silent" (no-events mode),
--     config = "return {...}",                  -- aard-scripts-data/config.lua
--     inveqConfig = "return {...}",             -- aard-inveq-data/config.lua (the import)
--     gmcp = { ... }, globals = { ... },        -- set before the script loads
--     settle = false,                           -- skip the first prompt (invmon handshake)
--   })
local T = require("testlib")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local EW = require("eqworld")

local M = {}

M.PROMPT = EW.PROMPT
M.ON = "You will now see inventory update tags."
M.OFF = "You will no longer see inventory update tags."

local script
function M.script()
  script = script or packager.script(T.root, "test")
  return script
end

local function write(path, text)
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end

function M.fresh(name, opts)
  opts = opts or {}
  local home = T.root .. "/build/test-home-eq-" .. name
  os.execute('rm -rf "' .. home .. '"')
  local responses = EW.responses{ offhandFree = opts.offhandFree }
  local inv = { state = "off" }
  if opts.invmon ~= "silent" then
    responses["invmon"] = function()
      inv.state = inv.state == "on" and "off" or "on"
      return (inv.state == "on" and M.ON or M.OFF) .. "\n\n" .. M.PROMPT
    end
  end
  for k, v in pairs(opts.responses or {}) do responses[k] = v end
  if opts.config then
    os.execute('mkdir -p "' .. home .. '/aard-scripts-data"')
    write(home .. "/aard-scripts-data/config.lua", opts.config)
  end
  if opts.inveqConfig then
    os.execute('mkdir -p "' .. home .. '/aard-inveq-data"')
    write(home .. "/aard-inveq-data/config.lua", opts.inveqConfig)
  end
  local fm = fakemudlet.new{ home = home, responses = responses }
  if opts.gmcp then fm.env.gmcp = opts.gmcp end
  for k, v in pairs(opts.globals or {}) do fm.env[k] = v end
  fm:load(M.script())
  if opts.settle ~= false then
    fm:line(M.PROMPT)
    fm:run()
    fm.sent, fm.screen = {}, {}
  end
  fm.invmon = inv
  return fm, home
end

function M.echoed(fm) return table.concat(fm.echoed) end
function M.has(fm, s) return string.find(table.concat(fm.echoed), s, 1, true) ~= nil end

return M
