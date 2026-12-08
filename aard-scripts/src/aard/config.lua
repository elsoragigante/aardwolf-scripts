-- aard.config: default settings and their validation. Lua 5.1, no Mudlet APIs.
-- The override mechanism (readOverrideFile) is copied from aard-invclean.
-- Users change settings in <profile>/aard-scripts-data/config.lua, e.g.
--   return { modelMaxAgeSec = 900, autoInvmon = false }
-- A bad value (wrong type or out of range) keeps the default and gives one
-- warning line; an unknown key gives one warning line.
local M = {}

-- Each setting: default, type, and for numbers a range.
M.SPECS = {
  -- Seconds to wait for one tagged block ({invdata}, {eqdata}, {keyring}).
  timeout = { default = 5, type = "number", min = 1, max = 60 },
  -- Minimum seconds between two commands of one read job.
  sendDelay = { default = 0.25, type = "number", min = 0, max = 5 },
  -- The prompt pattern (Lua), anchored after any "[*...*] " bonus indicators.
  promptPattern = { default = "^%[%d+/%d+hp .-%] >", type = "string" },
  -- Turn invmon on automatically once the first prompt is seen.
  autoInvmon = { default = true, type = "boolean" },
  -- Turn it on automatically even while aard-invclean is installed (its
  -- keep/sell/dispose stop on the extra tag lines; see docs/formats.md).
  invmonWithInvclean = { default = false, type = "boolean" },
  -- Seconds to wait for the invmon toggle's reply.
  invmonTimeout = { default = 5, type = "number", min = 1, max = 60 },
  -- Without invmon events the model counts as stale after this many seconds.
  modelMaxAgeSec = { default = 1800, type = "number", min = 30, max = 86400 },
  -- Seconds an "added" event (action 4/10) waits for its {invitem} row.
  invitemWaitSec = { default = 2, type = "number", min = 0, max = 30 },
  -- Re-read the parts of the inventory that hold dirty items on its own.
  autoRefresh = { default = true, type = "boolean" },
  -- Quiet seconds before such a refresh starts.
  refreshDelaySec = { default = 3, type = "number", min = 0, max = 300 },
  -- Events kept in memory (aard events shows the last 20).
  eventsKept = { default = 100, type = "number", min = 20, max = 1000 },
  -- Events copied into drift.log with each drift report.
  driftEvents = { default = 30, type = "number", min = 0, max = 1000 },
  -- Timers differing by at most this many seconds count as equal in a diff.
  timerToleranceSec = { default = 120, type = "number", min = 0, max = 86400 },
  -- drift.log is rotated to drift.log.1 above this many bytes.
  driftLogMaxBytes = { default = 200000, type = "number", min = 10000, max = 10000000 },
}

M.packageName = "aard-scripts"

-- A fresh table of defaults.
function M.defaults()
  local cfg = {}
  for k, spec in pairs(M.SPECS) do cfg[k] = spec.default end
  cfg.packageName = M.packageName
  return cfg
end

local function checkValue(k, v, spec)
  if type(v) ~= spec.type then
    return string.format("setting '%s' must be a %s, got %s; using the default %s",
      k, spec.type, type(v), tostring(spec.default))
  end
  if spec.type == "number" then
    if v ~= v or (spec.min and v < spec.min) or (spec.max and v > spec.max) then
      return string.format("setting '%s' = %s is out of range %s..%s; using the default %s",
        k, tostring(v), tostring(spec.min), tostring(spec.max), tostring(spec.default))
    end
  end
  if k == "promptPattern" then
    local ok = pcall(string.find, "", v)
    if not ok or string.sub(v, 1, 1) ~= "^" then
      return "setting 'promptPattern' must be a valid Lua pattern starting with ^; using the default"
    end
  end
  return nil
end

-- Copy valid known keys of `overrides` into `cfg`. Returns warnings.
function M.apply(cfg, overrides)
  local warnings = {}
  if type(overrides) ~= "table" then
    return { "config.lua must return a table; using the defaults" }
  end
  local keys = {}
  for k in pairs(overrides) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local v = overrides[k]
    local spec = M.SPECS[k]
    if not spec then
      warnings[#warnings + 1] = "unknown setting '" .. k .. "' ignored"
    else
      local bad = checkValue(k, v, spec)
      if bad then
        warnings[#warnings + 1] = bad
        cfg[k] = spec.default
      else
        cfg[k] = v
      end
    end
  end
  return warnings
end

-- Read an override file in an empty environment. It either returns a table
-- or assigns globals. Returns the table; nil when the file does not exist;
-- nil and a message when it does not load or run.
function M.readOverrideFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  f:close()
  local chunk, err = loadfile(path)
  if not chunk then return nil, err end
  local env = {}
  setfenv(chunk, env)
  local ok, ret = pcall(chunk)
  if not ok then return nil, tostring(ret) end
  if type(ret) == "table" then return ret end
  return env
end

-- Defaults + the file at `path`. Returns cfg, warnings, loaded(bool).
function M.load(path)
  local cfg = M.defaults()
  local overrides, err = M.readOverrideFile(path)
  if overrides then
    return cfg, M.apply(cfg, overrides), true
  end
  if err then return cfg, { "config.lua not loaded (" .. tostring(err) .. "); using the defaults" }, false end
  return cfg, {}, false
end

return M
