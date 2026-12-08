-- aard.eq_deep (ported from aard-inveq 0.5.1, inveq.deep): look up carried items with `invdetails <id>` to find something
-- for empty slots that no compare table covers ("unchecked" in
-- inveq.analyze). Lua 5.1, no Mudlet APIs: it runs as a job on an
-- inveq.scan scanner, whose transport is injected.
--
--   local d = deep.new{ scanner = scanner, config = config }
--   d:run({
--     unchecked  = analysis.unchecked,  -- { { flag, slots }, ... }
--     invdata    = scanResult.invdata,
--     level      = 25 or nil,           -- character level, if known
--     onProgress = function(done, total) end,  -- every 10 items
--   }, function(result) end)
--   scanner:stop()                      -- `inveq stop`: result.status "stopped"
--
-- Carried items whose invdata type is in config.deepTypes are looked up one at
-- a time (same pacing as a scan). Parsed invdetails are cached by object id
-- for the life of `d`; ids no longer in invdata are dropped at each run.
--
-- result = {
--   status = "ok" | "stopped" | "failed",
--   total, done, fetched, fromCache,   -- item counts
--   level,                             -- the level used to filter, or nil
--   tooHigh,                           -- items dropped for their level
--   errors = { "invdetails 123: timeout", ... },
--   found  = { { flag, slots, items = { {id, name, level, score, warnings, ids, count}, ... } }, ... },
-- }
-- found has one entry per unchecked flag, items best score first, at most
-- config.maxEmpty, exact duplicates merged (inveq.analyze.collapse: ids,
-- count). Alignment flags never filter: they go into warnings.
local defaults = require("aard.eq_defaults")
local analyze = require("aard.eq_analyze")
local sender = require("aard.sender")

local M = {}

M.PROGRESS_EVERY = 10
M.ALIGN_FLAGS = { "anti-good", "anti-evil", "anti-neutral" }

local Deep = {}
Deep.__index = Deep

function M.new(opts)
  return setmetatable({
    scanner = assert(opts.scanner, "deep.new: scanner is required"),
    config = opts.config or defaults,
    cache = {},
  }, Deep)
end

local function setting(config, key)
  local v = config and config[key]
  if v == nil then v = defaults[key] end
  return v
end

function Deep:cacheSize()
  local n = 0
  for _ in pairs(self.cache) do n = n + 1 end
  return n
end

-- Carried items to look up, in invdata order.
function M.itemsToCheck(invdata, deepTypes)
  local types = {}
  for _, t in ipairs(deepTypes or {}) do types[t] = true end
  local out = {}
  for _, item in ipairs((invdata and invdata.items) or {}) do
    if item.wearloc == -1 and types[item.type] then out[#out + 1] = item end
  end
  return out
end

function M.warningsFor(details)
  local out = {}
  for _, flag in ipairs(M.ALIGN_FLAGS) do
    if details.flagSet and details.flagSet[flag] then out[#out + 1] = flag end
  end
  return out
end

-- Start the lookups. Returns true, or false and a reason.
function Deep:run(job, onDone)
  local cfg = self.config
  local found, byFlag = {}, {}
  for _, u in ipairs(job.unchecked or {}) do
    local entry = { flag = u.flag, slots = u.slots, items = {} }
    found[#found + 1] = entry
    byFlag[u.flag] = entry
  end
  local result = {
    found = found, errors = {}, done = 0, fetched = 0, fromCache = 0,
    tooHigh = 0, level = job.level,
  }
  if not job.invdata then
    return false, "no invdata (run eqcheck first)"
  end
  local items = M.itemsToCheck(job.invdata, setting(cfg, "deepTypes"))
  result.total = #items

  local run, why = self.scanner:startJob(result, function(r)
    for _, entry in ipairs(r.found) do
      table.sort(entry.items, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
      end)
      entry.items = analyze.collapse(entry.items)
      local keep = setting(cfg, "maxEmpty")
      for i = #entry.items, keep + 1, -1 do entry.items[i] = nil end
    end
    if onDone then onDone(r) end
  end)
  if not run then return false, why end

  -- Drop cached entries for items no longer carried.
  local carried = {}
  for _, item in ipairs(job.invdata.items or {}) do carried[item.id] = true end
  for id in pairs(self.cache) do
    if not carried[id] then self.cache[id] = nil end
  end

  local function consider(item, details)
    local entry = details.wearloc and byFlag[details.wearloc]
    if not entry then return end
    local level = details.level or item.level
    if job.level and level and level > job.level then
      result.tooHigh = result.tooHigh + 1
      return
    end
    entry.items[#entry.items + 1] = {
      id = item.id,
      name = item.name,
      level = level,
      score = details.score or 0,
      warnings = M.warningsFor(details),
    }
  end

  local i = 0
  local step -- forward declaration

  local function advance()
    result.done = result.done + 1
    if job.onProgress and result.done % M.PROGRESS_EVERY == 0 and result.done < result.total then
      job.onProgress(result.done, result.total)
    end
  end

  step = function()
    while true do
      if self.scanner.run ~= run then return end
      i = i + 1
      local item = items[i]
      if not item then
        self.scanner:finishJob(run, "ok")
        return
      end
      local cached = self.cache[item.id]
      if cached then
        result.fromCache = result.fromCache + 1
        consider(item, cached)
        advance()
      else
        local cmd = sender.invdetailsCommand(item.id)
        if not cmd then
          result.errors[#result.errors + 1] = "bad object id " .. tostring(item.id)
          advance()
        else
        self.scanner:request(run, "invdetails", cmd, function(r)
          local details
          if r.status == "ok" then
            for _, d in ipairs(r.parsed or {}) do
              if d.id == item.id then details = d end
            end
            if not details then
              result.errors[#result.errors + 1] = cmd .. ": no data"
            end
          else
            result.errors[#result.errors + 1] = cmd .. ": " .. r.status
          end
          if details then
            result.fetched = result.fetched + 1
            self.cache[item.id] = details
            consider(item, details)
          end
          advance()
          step()
        end)
        return
        end
      end
    end
  end

  step()
  return true
end

return M
