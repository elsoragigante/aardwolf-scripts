-- The built package script on a fake game for the ported aard-invclean glue
-- tests (Session C). Lua 5.1.
--
--   local fm, home = IG.fresh(name, {
--     respond = function(cmd) -> text or nil,  -- the old test's fake game (by-id
--                                               -- commands, invdata, invdetails, ...)
--     rows = function() -> { row strings },     -- the game's carried rows now (for tags)
--     invmon = "on" (default: the toggle answers, events on) | "off" (the toggle
--              answers "no longer": the model has no events) | "silent",
--     eqdata = true: the world answers eqdata itself (default: nothing worn),
--     eq = nil (the built-in eqcheck is taken away: aard-invclean's tests ran
--          without aard-inveq) | "builtin" (the real one; the world must answer
--          wearable/eqdata/compare) | a stub inveq.api table (ic_inveqworld.stubApi),
--     rules = "return { ... }" (default: sellTypes { 10 }, as the old tests;
--             false: no rules file, the template is written on first use),
--     home = path, keepHome = true: reuse a home (a reload keeps its files),
--     config = "return { ... }",
--     files = { ["aard-invclean-data/marks.lua"] = text, ... },
--     globals = { ... }, gmcpLevel = n, latency = s,
--     settle = false: no first prompt (no invmon handshake yet),
--   })
--
-- What the new package sends besides the old game's commands is answered
-- here: `invmon` (the toggle), `eqdata` (nothing worn: an empty block).
-- With invmon on, each by-id command's reply is preceded by the tags the
-- change produces: `{invmon}3,<id>,-1,-1` for an item that left the
-- inventory, `{invitem}<row>` (no color codes) for a changed row. SYNTHETIC:
-- no capture of a sell/drop/keep with invmon on in the same order exists
-- (docs/formats.md, "Still unconfirmed"); the tags come before the message,
-- as for put/get in invmon_01.
local T = require("testlib")
local packager = require("packager")
local fakemudlet = require("fakemudlet")
local colors = require("aard.colors")

local M = {}

M.PROMPT = "[833/833hp 609/609mn 957/957mv 0qt 954tnl] > "
M.ON = "You will now see inventory update tags."
M.OFF = "You will no longer see inventory update tags."

local script
function M.script()
  script = script or packager.script(T.root, "test")
  return script
end

local function write(path, text)
  local dir = string.match(path, "^(.*)/[^/]*$")
  os.execute('mkdir -p "' .. dir .. '"')
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end

local function byId(rows)
  local t = {}
  for _, r in ipairs(rows or {}) do
    local id = string.match(r, "^(%d+),")
    if id then t[id] = r end
  end
  return t
end

-- The tags a change of the carried rows produces (synthetic, see above).
function M.tagsFor(before, after)
  local out = {}
  local b, a = byId(before), byId(after)
  local ids = {}
  for id in pairs(b) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    if not a[id] then
      out[#out + 1] = "{invmon}3," .. id .. ",-1,-1"
    elseif a[id] ~= b[id] then
      out[#out + 1] = "{invitem}" .. colors.strip(a[id])
    end
  end
  return out
end

function M.fresh(name, opts)
  opts = opts or {}
  local home = T.root .. "/build/test-ic-" .. name
  if opts.home then home = opts.home end
  if not opts.keepHome then os.execute('rm -rf "' .. home .. '"') end
  os.execute('mkdir -p "' .. home .. '/aard-scripts-data"')
  if opts.rules ~= false and not opts.keepHome then
    write(home .. "/aard-scripts-data/rules.lua", opts.rules or "return { sellTypes = { 10 } }\n")
  end
  if opts.config then write(home .. "/aard-scripts-data/config.lua", opts.config) end
  for rel, text in pairs(opts.files or {}) do write(home .. "/" .. rel, text) end
  local state = { invmon = "off" }
  local mode = opts.invmon or "on"
  local respond = opts.respond or function() return nil end
  local function answer(cmd)
    if cmd == "invmon" then
      if mode == "silent" then return nil end
      if mode == "off" then return M.OFF .. "\n\n" .. M.PROMPT end
      state.invmon = state.invmon == "on" and "off" or "on"
      return (state.invmon == "on" and M.ON or M.OFF) .. "\n\n" .. M.PROMPT
    end
    if cmd == "eqdata" and not opts.eqdata then return "{eqdata}\n{/eqdata}\n" .. M.PROMPT end
    local before
    if opts.rows then
      before = {}
      for i, r in ipairs(opts.rows()) do before[i] = r end
    end
    local text = respond(cmd)
    if text and before and state.invmon == "on" and string.find(cmd, "^%l+ %d+$")
      and not string.find(cmd, "^invd") then
      local tags = M.tagsFor(before, opts.rows())
      if #tags > 0 then text = table.concat(tags, "\n") .. "\n" .. text end
    end
    return text
  end
  local responses = setmetatable({}, { __index = function() return answer end })
  local fm = fakemudlet.new{ home = home, responses = responses, latency = opts.latency }
  for k, v in pairs(opts.globals or {}) do fm.env[k] = v end
  fm:load(M.script())
  fm.world = state
  local ic = fm.env.aard.ic
  if ic then
    if opts.eq == nil then
      ic.eqFn = function() return nil end
    elseif type(opts.eq) == "table" then
      local api = opts.eq
      ic.eqFn = function() return { isBusy = function() return api.isBusy() end, api = { public = api } } end
    end
  end
  if opts.gmcpLevel then fm:gmcpStatus(opts.gmcpLevel) end
  -- the first prompt: the invmon handshake (aard-scripts' default)
  if opts.settle ~= false then
    fm:line(M.PROMPT)
    fm:run()
    fm.sent = {}
  end
  return fm, home
end

function M.out(fm) return table.concat(fm.echoed) end
function M.has(fm, text) return string.find(M.out(fm), text, 1, true) ~= nil end

function M.readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- The old link commands, as the new glue writes them.
function M.linkCode(kind, arg)
  if kind == "prepare" then return 'if aard and aard.icPrepare then aard.icPrepare("' .. arg .. '") end' end
  if kind == "confirm" then return "if aard and aard.icConfirm then aard.icConfirm() end" end
  if kind == "cancel" then return "if aard and aard.icCancel then aard.icCancel() end" end
  return 'if aard and aard.icClick then aard.icClick("' .. kind .. '", "' .. arg .. '") end'
end

return M
