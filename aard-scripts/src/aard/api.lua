-- aard.api: the internal API other parts of aard-scripts (Sessions B-D) use.
-- Pure Lua 5.1. See docs/api.md.
--
--   local api = require("aard.api").new(engine)
--   api.version                      1
--   api.carried() / worn() / keyring() / contents(bagId) / item(id) / counts()
--   api.generation() / gearGeneration() / charLevel()
--   api.onChange(fn) -> unsubscribe  fn(changeType, ids, info)
--   api.ensure(cb)                   cb(ok, err)   seeds when empty or stale
--   api.verify(cb)                   cb(report)    one invdata, drift applied
--   api.isBusy() / isStale() / status()
--
-- Every function catches its own errors (nil, "error: ..." instead of a
-- throw). Views return copies: changing them never changes the model.
-- Callbacks run exactly once, through pcall.
local modelmod = require("aard.model")

local M = {}

M.VERSION = 1

local function copies(list)
  local out = {}
  for i, it in ipairs(list or {}) do out[i] = modelmod.copyItem(it) end
  return out
end

function M.new(engine)
  local api = { version = M.VERSION }
  local m = function() return engine.model end

  local function safe(fn)
    return function(...)
      local res = { pcall(fn, ...) }
      if not res[1] then return nil, "error: " .. tostring(res[2]) end
      return unpack(res, 2, table.maxn(res))
    end
  end

  api.carried = safe(function() return copies(m():carried()) end)
  api.worn = safe(function() return copies(m():worn()) end)
  api.keyring = safe(function() return copies(m():keyring()) end)
  api.contents = safe(function(bagId) return copies(m():contents(tonumber(bagId))) end)
  api.item = safe(function(id) return modelmod.copyItem(m():get(tonumber(id))) end)
  api.counts = safe(function() return m():counts() end)
  api.generation = safe(function() return m().generation end)
  api.gearGeneration = safe(function() return m().gearGeneration end)
  api.charLevel = safe(function() return m().charLevel end)
  api.isBusy = safe(function() return engine:isBusy() end)
  api.isStale = safe(function() return (engine:isStale()) end)
  api.status = safe(function() return engine:status() end)
  api.location = safe(function(id)
    local it = m():get(tonumber(id))
    return it and modelmod.location(it) or nil
  end)

  -- fn(changeType, ids, info): changeType is one of add, update, remove,
  -- move, wear, unwear, dirty, level, replace, scope.
  api.onChange = safe(function(fn)
    if type(fn) ~= "function" then return function() end end
    return m():onChange(function(kind, ids, info)
      local copy = {}
      for i, id in ipairs(ids or {}) do copy[i] = id end
      fn(kind, copy, info)
    end)
  end)

  api.ensure = function(cb)
    local done = require("aard.engine").once(cb)
    local ok, err = pcall(function() engine:ensure(done) end)
    if not ok then done(false, "error: " .. tostring(err)) end
  end

  api.verify = function(cb)
    local done = require("aard.engine").once(cb)
    local ok, err = pcall(function() engine:verify(done) end)
    if not ok then done({ status = "failed", ok = false, error = "error: " .. tostring(err),
      added = {}, removed = {}, changed = {} }) end
  end

  return api
end

return M
