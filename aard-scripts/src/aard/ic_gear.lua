-- aard.ic_gear (ported from aard-invclean 0.5.0, invclean.gear): ask aard-inveq (if installed) which carried items it
-- considers upgrades or empty-slot candidates. Lua 5.1, no Mudlet APIs: the
-- glue passes the API table it finds in the `inveq` global, and the timers.
-- There is no require between packages; aard-inveq's contract is its
-- docs/api.md (version 1).
--
--   local h = gear.inveqCandidates({
--     api         = inveq and inveq.api (anything; checked here),
--     timer       = function(seconds, fn) -> handle,
--     cancelTimer = function(handle),
--     timeout     = seconds (config.inveqTimeoutSec, default 30),
--   }, function(info) end)
--   h.cancel()   -- `invclean stop`: the callback never runs
--
-- callback(info) runs exactly once (unless cancelled), possibly before
-- inveqCandidates returns:
--   info = { available = false, reason = "not installed" | "api version 2"
--            | "busy" | "timeout" | "error: ..." | ... }
--   info = { available = true, byId = { ["<id>"] = { kind = "upgrade"|"empty",
--            slot, score, wornScore, diff } }, count = n, unchecked = { "above" },
--            time }
-- An id inveq lists as both an upgrade and an empty-slot candidate is kept
-- as the upgrade. Ids that are not whole positive numbers are ignored.
local M = {}

M.API_VERSION = 1
M.DEFAULT_TIMEOUT = 30

-- "4001808540" or nil (same rule as invclean.actions.idString).
local function idString(id)
  if type(id) == "number" then
    if id ~= id or id < 1 or id ~= math.floor(id) or id >= 1e15 then return nil end
    id = string.format("%.0f", id)
  end
  if type(id) ~= "string" or #id > 15 or not string.find(id, "^%d+$") then return nil end
  return id
end
M.idString = idString

-- The API's result as an invclean info table.
function M.convert(result)
  if type(result) ~= "table" then return { available = false, reason = "bad result" } end
  if result.ok ~= true then
    return { available = false, reason = tostring(result.error or "failed") }
  end
  local byId, count = {}, 0
  local function add(e, kind)
    if type(e) ~= "table" then return end
    local id = idString(e.id)
    if not id or byId[id] then return end
    byId[id] = { kind = kind, slot = tostring(e.slot or "?"), score = tonumber(e.score),
      wornScore = tonumber(e.wornScore), diff = tonumber(e.diff) }
    count = count + 1
  end
  for _, e in ipairs(type(result.upgrades) == "table" and result.upgrades or {}) do add(e, "upgrade") end
  for _, e in ipairs(type(result.emptySlot) == "table" and result.emptySlot or {}) do add(e, "empty") end
  local unchecked = {}
  for _, s in ipairs(type(result.unchecked) == "table" and result.unchecked or {}) do
    unchecked[#unchecked + 1] = tostring(s)
  end
  return { available = true, byId = byId, count = count, unchecked = unchecked, time = result.time }
end

function M.inveqCandidates(o, callback)
  o = o or {}
  local done, cancelled, timerHandle = false, false, nil
  local function finish(info)
    if done then return end
    done = true
    if timerHandle ~= nil and o.cancelTimer then pcall(o.cancelTimer, timerHandle) end
    timerHandle = nil
    if not cancelled then callback(info) end
  end
  local handle = { cancel = function()
    cancelled = true
    finish({ available = false, reason = "stopped" })
  end }

  local api = o.api
  if type(api) ~= "table" then
    finish({ available = false, reason = "not installed" })
    return handle
  end
  local okV, version = pcall(function() return api.version end)
  if not okV or version ~= M.API_VERSION then
    finish({ available = false, reason = "api version " .. (okV and tostring(version) or "unreadable") })
    return handle
  end
  local okF, fn = pcall(function() return api.getCandidates end)
  if not okF or type(fn) ~= "function" then
    finish({ available = false, reason = "no getCandidates" })
    return handle
  end
  local ok, err = pcall(fn, {}, function(result)
    local okC, info = pcall(M.convert, result)
    finish(okC and info or { available = false, reason = "bad result" })
  end)
  if not ok then
    finish({ available = false, reason = "error: " .. tostring(err) })
    return handle
  end
  if not done then
    timerHandle = o.timer(tonumber(o.timeout) or M.DEFAULT_TIMEOUT, function()
      timerHandle = nil
      finish({ available = false, reason = "timeout" })
    end)
  end
  return handle
end

-- Whether inveq is scanning now (false when absent or on any error).
function M.inveqBusy(api)
  if type(api) ~= "table" then return false end
  local ok, busy = pcall(function()
    if api.version ~= M.API_VERSION or type(api.isBusy) ~= "function" then return false end
    return api.isBusy()
  end)
  return ok and busy == true
end

function M.unavailableLine(reason)
  return "aard-inveq not available (" .. tostring(reason) .. "): gear was not checked for upgrades"
end

-- "upgrade for body (+25)" / "fills empty second"
function M.describe(c)
  if not c then return "" end
  if c.kind == "upgrade" then
    return "upgrade for " .. c.slot .. (c.diff and (" (+" .. tostring(c.diff) .. ")") or "")
  end
  return "fills empty " .. c.slot
end

return M
