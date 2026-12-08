-- inveq.api: the small public API other packages may call (aard-invclean
-- does). Lua 5.1, no Mudlet APIs: the glue injects the scanner, timers and
-- clocks. Read-only: it runs the same scan and analysis as `eqcheck`
-- (wearable, eqdata, compare <slot> wearable, invdata) and prints nothing.
-- docs/api.md is the contract; keep the two in step.
--
--   local state = api.new{
--     isBusy      = function() -> true while a scan, deep lookup or recording runs,
--     scan        = function(onDone) -> ok, why   -- starts inveq's normal scan
--     stop        = function()                    -- stops that scan
--     analyze     = function(scanResult) -> analysis (inveq.analyze with the user's config)
--     timer       = function(seconds, fn) -> handle,
--     cancelTimer = function(handle),
--     clock       = function() -> seconds (for maxAge),
--     now         = function() -> os.time() (result.time),
--   }
--   state.public                  -- the table published as inveq.api
--   state:remember(analysis)      -- a fresh eqcheck analysis (reused with maxAge)
--   state:shutdown()              -- uninstall: cancel the watchdog
--
-- inveq.api = {
--   version = 1,
--   getCandidates(opts, callback) -> true (callback(result) runs exactly once,
--                                    possibly before getCandidates returns)
--   isBusy() -> boolean           -- inveq is scanning, looking up or recording
-- }
-- opts = { maxAge = seconds (reuse an analysis at most this old; default:
--          always scan), timeout = seconds (default 60) }
-- result = {
--   ok = boolean, error = nil | "busy" | "timeout" | "stopped" | "scan failed"
--        | "not ready: ..." | "internal error: ...",
--   detail = string or nil (the scan's errors),
--   upgrades  = { { id, slot, score, wornScore, diff, name, level }, ... },
--   emptySlot = { { id, slot, slots, score, name, level }, ... },
--   unchecked = { "above", ... },
--   skipped   = { { slot = "second", reason = "shield" | "held" | "ignored" }, ... } (0.5.1)
--   warnings  = { "compare head: timeout", ... },
--   time = os.time(),
-- }
-- Ids are Lua numbers (whole numbers above 2^31: format them with "%.0f").
local analyzeMod = require("inveq.analyze")

local M = {}

M.VERSION = 1
M.DEFAULT_TIMEOUT = 60

local function copy(list)
  local out = {}
  for i, v in ipairs(list or {}) do out[i] = v end
  return out
end

local function idsOf(item)
  if type(item.ids) == "table" and #item.ids > 0 then return item.ids end
  return { item.id }
end

-- The id lists of an analysis (inveq.analyze). Every id of a merged
-- duplicate is listed, so each entry is one object.
function M.candidates(analysis)
  local upgrades, empty = {}, {}
  analysis = analysis or {}
  for _, u in ipairs(analysis.upgrades or {}) do
    for _, id in ipairs(idsOf(u.item)) do
      upgrades[#upgrades + 1] = { id = id, slot = u.slot, score = u.item.score,
        wornScore = u.worn and u.worn.score, diff = u.gain, name = u.item.name, level = u.item.level }
    end
  end
  for _, e in ipairs(analysis.empties or {}) do
    for _, cand in ipairs(e.candidates or {}) do
      for _, id in ipairs(idsOf(cand)) do
        empty[#empty + 1] = { id = id, slot = e.slots[1], slots = copy(e.slots), score = cand.score,
          name = cand.name, level = cand.level }
      end
    end
  end
  local skipped = {}
  for _, s in ipairs(analysis.skipped or {}) do
    skipped[#skipped + 1] = { slot = s.slot, reason = s.reason }
  end
  return upgrades, empty, analyzeMod.uncheckedSlots(analysis), skipped
end

function M.success(analysis, time, warnings)
  local up, empty, unchecked, skipped = M.candidates(analysis)
  return { ok = true, upgrades = up, emptySlot = empty, unchecked = unchecked, skipped = skipped,
    warnings = copy(warnings), time = time }
end

function M.failure(err, time, detail)
  return { ok = false, error = err, detail = detail, upgrades = {}, emptySlot = {},
    unchecked = {}, skipped = {}, warnings = {}, time = time }
end

-- The error word for a scan that did not finish with status "ok".
function M.scanError(scanResult)
  if scanResult.status == "stopped" then return "stopped" end
  for _, e in ipairs(scanResult.errors or {}) do
    if string.find(e, ": timeout$") then return "timeout" end
  end
  return "scan failed"
end

local State = {}
State.__index = State

function M.new(d)
  local s = setmetatable({ d = d, recent = nil, watchdog = nil, running = false }, State)
  local function now()
    local ok, t = pcall(d.now or os.time)
    return ok and t or nil
  end
  s.public = { version = M.VERSION }

  function s.public.isBusy()
    local ok, busy = pcall(d.isBusy)
    return not ok or busy == true
  end

  function s.public.getCandidates(opts, callback)
    if type(callback) ~= "function" then return false end
    local called = false
    local watchdog
    local function reply(r)
      if called then return end
      called = true
      s.running = false
      if watchdog then
        if s.watchdog == watchdog then s.watchdog = nil end
        pcall(d.cancelTimer, watchdog)
        watchdog = nil
      end
      pcall(callback, r)
    end
    local ok, err = pcall(function()
      opts = type(opts) == "table" and opts or {}
      local maxAge = tonumber(opts.maxAge)
      if maxAge and maxAge > 0 and s.recent and d.clock() - s.recent.at <= maxAge then
        return reply(M.success(s.recent.analysis, now(), s.recent.warnings))
      end
      if s.public.isBusy() then return reply(M.failure("busy", now())) end
      s.running = true
      local started, why = d.scan(function(scanResult)
        if called then return end
        if scanResult.status ~= "ok" then
          return reply(M.failure(M.scanError(scanResult), now(),
            table.concat(scanResult.errors or {}, "; ")))
        end
        local okA, analysis = pcall(d.analyze, scanResult)
        if not okA then return reply(M.failure("internal error: " .. tostring(analysis), now())) end
        s.recent = { analysis = analysis, at = d.clock(), warnings = copy(scanResult.errors) }
        reply(M.success(analysis, now(), scanResult.errors))
      end)
      if called then return end
      if not started then
        s.running = false
        if why == "a scan is already running" or why == "another capture is pending" then
          return reply(M.failure("busy", now()))
        end
        return reply(M.failure("not ready: " .. tostring(why), now()))
      end
      local seconds = tonumber(opts.timeout) or M.DEFAULT_TIMEOUT
      watchdog = d.timer(seconds, function()
        if called then return end
        local mine = s.running
        reply(M.failure("timeout", now(), "no result after " .. seconds .. " s"))
        if mine then pcall(d.stop) end
      end)
      s.watchdog = watchdog
    end)
    if not ok then
      if s.running then pcall(d.stop) end
      reply(M.failure("internal error: " .. tostring(err), now()))
    end
    return true
  end

  return s
end

-- A fresh eqcheck analysis: getCandidates with maxAge may reuse it.
function State:remember(analysis, warnings)
  self.recent = { analysis = analysis, at = self.d.clock(), warnings = warnings }
end

function State:shutdown()
  if self.watchdog then pcall(self.d.cancelTimer, self.watchdog) end
  self.watchdog = nil
end

return M
