-- aard.eq_api: the COMPATIBILITY SHIM for aard-inveq's public API (its
-- docs/api.md, version 1), fed by aard.eq's analysis and its cache. Lua 5.1,
-- no Mudlet APIs. Ported from aard-inveq 0.5.1 (inveq.api).
--
-- aard-invclean 0.5.x calls inveq.api.getCandidates through the `inveq`
-- global; while the OLD aard-invclean is installed, aard-scripts publishes
-- this table there (docs/api.md, "The inveq shim"). That publication is TO
-- BE REMOVED in Session D, with the old packages. The table itself stays:
-- since Session C aard.ic calls the same functions in process
-- (aard.eq's q.api.public) for GEAR-CANDIDATE.
--
--   local state = eqapi.new{
--     isBusy      = function() -> true while eq or the engine reads,
--     run         = function(onDone) -> ok, why   -- aard.eq's pipeline (eqcheck, no report)
--     stop        = function(),
--     timer, cancelTimer, clock (maxAge), now (result.time),
--   }
--   state.public            { version = 1, getCandidates(opts, cb), isBusy() }
--   state:remember(analysis, warnings)
--   state:shutdown()
--
-- Contract kept from aard-inveq (docs/api.md there): callback exactly once,
-- inside pcall, possibly before getCandidates returns; "busy" while anything
-- reads; opts.maxAge reuses the last analysis at most that old without
-- running anything; otherwise eqcheck's pipeline runs (which itself may
-- serve its gearGeneration-keyed cache with zero commands); opts.timeout
-- (default 60) answers "timeout" and stops the run.
-- result = { ok, error, detail, upgrades = { {id, slot, score, wornScore, diff, name, level} },
--            emptySlot = { {id, slot, slots, score, name, level} }, unchecked = { slot },
--            skipped = { {slot, reason} }, warnings, time }
local analyzeMod = require("aard.eq_analyze")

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

-- The id lists of an analysis. Every id of a merged duplicate is listed.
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

-- The error word for a run that did not end "ok".
function M.runError(outcome)
  if outcome.status == "stopped" then return "stopped" end
  if outcome.status == "busy" then return "busy" end
  for _, e in ipairs(outcome.errors or {}) do
    if string.find(e, ": timeout$") or string.find(e, ": timeout;") then return "timeout" end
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
      local started, why = d.run(function(outcome)
        if called then return end
        if outcome.status ~= "ok" then
          if string.find(tostring(outcome.error), "^internal error: ") then
            return reply(M.failure(outcome.error, now()))
          end
          return reply(M.failure(M.runError(outcome), now(),
            table.concat(outcome.errors or {}, "; ")))
        end
        s.recent = { analysis = outcome.analysis, at = d.clock() - (outcome.age or 0),
          warnings = copy(outcome.errors) }
        reply(M.success(outcome.analysis, now(), outcome.errors))
      end)
      if called then return end
      if not started then
        s.running = false
        if why == "a scan is already running" or string.find(tostring(why), "^busy") then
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

-- A fresh analysis (eqcheck or the API): getCandidates with maxAge may reuse it.
function State:remember(analysis, warnings, at)
  self.recent = { analysis = analysis, at = at or self.d.clock(), warnings = warnings }
end

function State:shutdown()
  if self.watchdog then pcall(self.d.cancelTimer, self.watchdog) end
  self.watchdog = nil
end

return M
