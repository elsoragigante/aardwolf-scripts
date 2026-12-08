-- inveq.config: default settings. Lua 5.1, no Mudlet APIs.
-- Change values here and rebuild, or set them at runtime: inveq.config.timeout = 8
local M = {}

-- Seconds to wait for one block (wearable, eqdata, a compare, invdata) to finish.
M.timeout = 5

-- Minimum seconds between two commands sent by a scan.
M.sendDelay = 0.25

-- Slot keywords a scan never compares, even when something is worn there.
M.ignore = { "sleeping" }

-- The game's prompt. Lines containing it are never hidden. Lua pattern for:
--   ^\[\d+/\d+hp .*\] >
M.promptPattern = "^%[%d+/%d+hp .-%] >"

-- Recorder: stop when no line has arrived for this many seconds after output
-- started, or after maxSeconds in total.
M.recordIdle = 2
M.recordMax = 20

-- Name of the installed Mudlet package (config.lua `mpackage`).
M.packageName = "aard-inveq"

-- eqcheck (inveq.analyze, inveq.deep, inveq.report) --------------------------

-- An upgrade must beat the worn item's score by at least this much.
M.minDiff = 1

-- At most this many upgrades per slot, best gain first.
M.maxPerSlot = 3

-- At most this many suggestions per group of empty slots, best score first.
M.maxEmpty = 3

-- Empty slots the analysis never reports.
M.ignoreSlots = { "sleeping" }

-- Empty slots never suggested and never listed (0.5.1), e.g. { "second" }
-- if you don't dual wield. Other packages see them as skipped, reason
-- "ignored". A list of slot names (strings).
M.ignoreEmptySlots = {}

-- Dual wield (0.5.1): while a shield is worn or an item is held, the empty
-- `second` slot is skipped ("second: skipped ..."), because Aardwolf removes
-- shield and held items when you dual wield. true: the shield no longer
-- blocks it (Paladin Guardians may use a shield with a second weapon; the
-- package cannot tell whether you are one). A held item still blocks it.
M.secondNeedsNoShield = false

-- `eqcheck deep`: invdata item types to look up with invdetails
-- (1 light, 3 wand, 4 stave, 5 weapon, 6 treasure, 7 armor).
M.deepTypes = { 1, 3, 4, 5, 6, 7 }

-- Character level for `eqcheck deep` when GMCP does not provide it. nil: don't
-- filter by level, show each item's level instead.
M.characterLevel = nil

-- true: a clickable [wear] link next to each upgrade. Clicking it sends
-- `wear <id>` (plus the slot for paired slots). Nothing is sent otherwise.
M.links = false

-- true: when the character's level (GMCP char.status) goes up, print a
-- reminder to run eqcheck. Never on login or when the level first appears.
M.levelHint = true

-- Keys the override file may set, and their Lua types.
M.TYPES = {
  timeout = "number", sendDelay = "number", ignore = "table",
  promptPattern = "string", recordIdle = "number", recordMax = "number",
  minDiff = "number", maxPerSlot = "number", maxEmpty = "number",
  ignoreSlots = "table", deepTypes = "table", characterLevel = "number",
  links = "boolean", levelHint = "boolean",
  ignoreEmptySlots = "table", secondNeedsNoShield = "boolean",
}

-- Extra checks for some keys (after the type check): true when valid.
M.VALIDATE = {
  ignoreEmptySlots = function(v)
    local n = 0
    for k in pairs(v) do
      if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
      n = n + 1
    end
    if n ~= #v then return false end
    for _, x in ipairs(v) do
      if type(x) ~= "string" then return false end
    end
    return true
  end,
}
M.VALIDATE_TEXT = { ignoreEmptySlots = "a list of slot names (strings)" }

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
    elseif M.VALIDATE[k] and not M.VALIDATE[k](v) then
      warnings[#warnings + 1] = string.format("setting '%s' must be %s; ignored",
        k, M.VALIDATE_TEXT[k] or ("a valid " .. want))
    else
      cfg[k] = v
    end
  end
  return warnings
end

-- Read an override file. It runs in an empty environment (no functions are
-- reachable) and either returns a table or assigns globals:
--   return { minDiff = 5, links = true }      or      minDiff = 5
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
