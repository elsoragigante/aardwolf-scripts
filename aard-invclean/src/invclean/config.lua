-- invclean.config: default settings. Lua 5.1, no Mudlet APIs.
-- The override mechanism (apply, readOverrideFile) is copied from aard-inveq.
-- Users change settings in <profile>/aard-invclean-data/config.lua, e.g.
--   return { keyWarnDays = 5 }
local M = {}

-- Seconds to wait for one block ({invdata}, {keyring}) to finish.
M.timeout = 5

-- Minimum seconds between two commands sent by a scan.
M.sendDelay = 0.25

-- The game's prompt. Lines containing it are never hidden. Lua pattern for:
--   ^\[\d+/\d+hp .*\] >
M.promptPattern = "^%[%d+/%d+hp .-%] >"

-- Keys with less time left than this many days are highlighted in the report.
M.keyWarnDays = 3

-- Deep scan: milliseconds to wait between two invdetails commands.
M.deepDelayMs = 150

-- Deep scan: at most this many invdetails commands per run. Rerunning
-- continues (cached items are skipped).
M.deepMax = 80

-- Actions (Session 3): milliseconds between two actions of a batch. The
-- sacrifice after a successful drop is sent at once, never delayed.
M.actionDelayMs = 300

-- Seconds to wait for the prompt after a mutating command; no reply in time
-- stops the queue. Fixed on purpose: not in TYPES, the settings file cannot
-- change it.
M.actionTimeout = 3

-- `invclean clean` (sell only) also offers GEAR / REVIEW items when true.
-- SELL and REFUSED items are always offered. Run eqcheck first.
M.cleanGear = true
M.cleanReview = true

-- aard-inveq (0.5.0, optional). `invclean plan` and `invclean clean` first
-- ask inveq.api.getCandidates which carried items are upgrades or fit an
-- empty slot (GEAR-CANDIDATE), waiting at most this many seconds. Nothing
-- of invclean's own is sent while waiting.
M.inveqTimeoutSec = 30

-- true: `invclean clean` never offers GEAR-CANDIDATE items (they are listed
-- as excluded on the confirmation screen). false: offered like GEAR.
M.cleanSkipCandidates = true

-- > 0: `invclean clean` leaves out GEAR items at most this many levels
-- above the character's level (GMCP), e.g. gear you will wear soon.
-- 0: off.
M.gearLevelMargin = 0

-- Name of the installed Mudlet package (config.lua `mpackage`).
M.packageName = "aard-invclean"

-- Keys the override file may set, and their Lua types.
M.TYPES = {
  timeout = "number", sendDelay = "number", promptPattern = "string",
  keyWarnDays = "number", deepDelayMs = "number", deepMax = "number",
  actionDelayMs = "number", cleanGear = "boolean", cleanReview = "boolean",
  inveqTimeoutSec = "number", cleanSkipCandidates = "boolean", gearLevelMargin = "number",
}

-- Copy known keys of `overrides` into `cfg`. Returns a list of warnings for
-- unknown keys and wrong types (those keys are skipped).
function M.apply(cfg, overrides)
  local warnings = {}
  local keys = {}
  for k in pairs(overrides) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local v = overrides[k]
    local want = M.TYPES[k]
    if not want then
      warnings[#warnings + 1] = "unknown setting '" .. k .. "' ignored"
    elseif type(v) ~= want then
      warnings[#warnings + 1] = string.format("setting '%s' must be a %s, got %s; ignored",
        k, want, type(v))
    else
      cfg[k] = v
    end
  end
  return warnings
end

-- Read an override file. It runs in an empty environment (no functions are
-- reachable) and either returns a table or assigns globals:
--   return { keyWarnDays = 5 }      or      keyWarnDays = 5
-- Returns the overrides table; nil when the file does not exist; or nil and
-- an error message when it does not load or run.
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

return M
