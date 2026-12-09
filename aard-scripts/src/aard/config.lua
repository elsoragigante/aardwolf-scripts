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
  -- OBSOLETE since 0.3.0 (still read without a warning, ignored): it let
  -- invmon be turned on while aard-invclean 0.5.0 was installed. The built-in
  -- invclean reads replies with tag lines in them; while the OLD aard-invclean
  -- is installed invmon is never turned on automatically (docs/formats.md).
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

  -- eqcheck (Session B) ---------------------------------------------------
  -- The model counts as freshly read (no refresh before eqcheck) for this
  -- many seconds after invdata + eqdata were applied, even without events.
  eqFreshSec = { default = 10, type = "number", min = 0, max = 3600 },
  -- A finished analysis is reused (no compare sent) while the gear is
  -- unchanged and it is at most this old.
  eqAnalysisMaxAgeSec = { default = 600, type = "number", min = 0, max = 86400 },

  -- aard-inveq 0.5.1's settings, same names and meaning (imported once from
  -- <profile>/aard-inveq-data/config.lua). timeout, sendDelay and
  -- promptPattern above are shared with it.
  -- Slot keywords never compared, even when something is worn there.
  ignore = { default = { "sleeping" }, type = "table", list = "string" },
  -- Recorder (aard record): stop after this many idle seconds once output
  -- started, or after recordMax seconds in total.
  recordIdle = { default = 2, type = "number", min = 0.25, max = 60 },
  recordMax = { default = 20, type = "number", min = 1, max = 300 },
  -- An upgrade must beat the worn item's score by at least this much.
  minDiff = { default = 1, type = "number", min = -100000, max = 100000 },
  -- At most this many upgrades per slot, best gain first.
  maxPerSlot = { default = 3, type = "number", min = 1, max = 100 },
  -- At most this many suggestions per group of empty slots, best first.
  maxEmpty = { default = 3, type = "number", min = 1, max = 100 },
  -- Empty slots the analysis never reports.
  ignoreSlots = { default = { "sleeping" }, type = "table", list = "string" },
  -- Empty slots never suggested and never listed, e.g. { "second" }.
  ignoreEmptySlots = { default = {}, type = "table", list = "string",
    listText = "a list of slot names (strings)" },
  -- Guardians: a shield does not block the empty second slot.
  secondNeedsNoShield = { default = false, type = "boolean" },
  -- eqcheck deep: invdata item types looked up with invdetails.
  deepTypes = { default = { 1, 3, 4, 5, 6, 7 }, type = "table", list = "number" },
  -- Character level when GMCP gives none (nil: not filtered).
  characterLevel = { default = nil, type = "number", min = 1, max = 1000 },
  -- Clickable [wear] links on upgrades (off by default).
  links = { default = false, type = "boolean" },
  -- The level-up reminder.
  levelHint = { default = true, type = "boolean" },

  -- invclean (Session C): aard-invclean 0.5.0's settings, same names and
  -- meaning (imported once from <profile>/aard-invclean-data/config.lua).
  -- timeout, sendDelay and promptPattern above are shared with it.
  -- Keys with less time left than this many days are highlighted in the report.
  keyWarnDays = { default = 3, type = "number", min = 0, max = 3650 },
  -- Deep scan: milliseconds between two invdetails commands.
  deepDelayMs = { default = 150, type = "number", min = 0, max = 10000 },
  -- Deep scan: at most this many invdetails per run (rerun to continue).
  deepMax = { default = 80, type = "number", min = 1, max = 10000 },
  -- Milliseconds between two actions of a batch (the sacrifice after its
  -- drop is never delayed). The verify read before an action comes on top.
  actionDelayMs = { default = 300, type = "number", min = 0, max = 60000 },
  -- `invclean clean` also offers GEAR / REVIEW items.
  cleanGear = { default = true, type = "boolean" },
  cleanReview = { default = true, type = "boolean" },
  -- Seconds to wait for the gear analysis (the built-in eqcheck) before
  -- planning without it.
  inveqTimeoutSec = { default = 30, type = "number", min = 1, max = 3600 },
  -- `invclean clean` never offers GEAR-CANDIDATE items (listed as excluded).
  cleanSkipCandidates = { default = true, type = "boolean" },
  -- > 0: `invclean clean` leaves out GEAR at most this many levels above
  -- your level (GMCP). 0: off.
  gearLevelMargin = { default = 0, type = "number", min = 0, max = 1000 },
  -- New in aard-scripts: verify (one invdata / invdata <bag>) before every
  -- Nth action. 1 = before every action (the default, the safest). N > 1:
  -- before the first action, then before every Nth, and at once after any
  -- anomaly or unexpected event; the actions in between are checked against
  -- the model only (no command). Faster, less safe.
  verifyEvery = { default = 1, type = "number", min = 1, max = 1000 },
}

-- The keys aard-inveq's config.lua could set (imported once, see
-- M.importInveq).
M.INVEQ_KEYS = { "timeout", "sendDelay", "ignore", "promptPattern", "recordIdle", "recordMax",
  "minDiff", "maxPerSlot", "maxEmpty", "ignoreSlots", "deepTypes", "characterLevel", "links",
  "levelHint", "ignoreEmptySlots", "secondNeedsNoShield" }

-- The keys aard-invclean 0.5.0's config.lua could set (imported once, see
-- M.importInvclean).
M.INVCLEAN_KEYS = { "timeout", "sendDelay", "promptPattern", "keyWarnDays", "deepDelayMs", "deepMax",
  "actionDelayMs", "cleanGear", "cleanReview", "inveqTimeoutSec", "cleanSkipCandidates", "gearLevelMargin" }

M.packageName = "aard-scripts"

-- A fresh table of defaults.
local function copyDefault(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for i, x in ipairs(v) do t[i] = x end
  return t
end

function M.defaults()
  local cfg = {}
  for k, spec in pairs(M.SPECS) do cfg[k] = copyDefault(spec.default) end
  cfg.packageName = M.packageName
  return cfg
end

local function show(v)
  if type(v) == "table" then
    local parts = {}
    for i, x in ipairs(v) do parts[i] = type(x) == "string" and string.format("%q", x) or tostring(x) end
    if #parts == 0 then return "{}" end
    return "{ " .. table.concat(parts, ", ") .. " }"
  end
  return tostring(v)
end
M.show = show

local function checkValue(k, v, spec)
  if type(v) ~= spec.type then
    return string.format("setting '%s' must be a %s, got %s; using the default %s",
      k, spec.type, type(v), show(spec.default))
  end
  if spec.type == "table" and spec.list then
    local n = 0
    for key in pairs(v) do
      if type(key) ~= "number" or key < 1 or key ~= math.floor(key) then n = -1 break end
      n = n + 1
    end
    local ok = n == #v
    if ok then
      for _, x in ipairs(v) do if type(x) ~= spec.list then ok = false end end
    end
    if not ok then
      return string.format("setting '%s' must be %s; using the default", k,
        spec.listText or ("a list of " .. spec.list .. "s"))
    end
  end
  if spec.type == "number" then
    if k == "verifyEvery" and v ~= math.floor(v) then
      return "setting 'verifyEvery' must be a whole number; using the default 1"
    end
    if v ~= v or (spec.min and v < spec.min) or (spec.max and v > spec.max) then
      return string.format("setting '%s' = %s is out of range %s..%s; using the default %s",
        k, tostring(v), tostring(spec.min), tostring(spec.max), show(spec.default))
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
M.checkValue = checkValue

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
        cfg[k] = copyDefault(spec.default)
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

-- A value as Lua source (numbers, strings, booleans, lists of them).
local function serialize(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) == "number" then return string.format("%.17g", v) end
  if type(v) == "table" then
    local parts = {}
    for i, x in ipairs(v) do parts[i] = serialize(x) end
    return "{ " .. table.concat(parts, ", ") .. " }"
  end
  return tostring(v)
end

-- The import store's text.
function M.storeText(imported, from)
  local keys = {}
  for k in pairs(imported) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = { "-- Imported once by aard-scripts from " .. tostring(from) .. ".",
    "-- aard-scripts-data/config.lua overrides these. Delete this file to import again.",
    "return {" }
  for _, k in ipairs(keys) do out[#out + 1] = "  " .. k .. " = " .. serialize(imported[k]) .. "," end
  out[#out + 1] = "}"
  return table.concat(out, "\n") .. "\n"
end

local function writeText(path, text)
  local f, err = io.open(path, "w")
  if not f then return false, err end
  f:write(text)
  f:close()
  return true
end

-- One-time import of an old package's settings. Keys of `keys` that the
-- new config does not set and the old file defines are adopted (validated
-- like any setting) and written to `storePath`; from then on the store is
-- read instead (the old file is never read again, and never written).
-- Returns imported (table), names (adopted now; empty when the store
-- existed), warnings, firstTime (bool: the store did not exist yet), and
-- the store's text. deferStore: do not write the store (the caller does,
-- aard.ic_import, once its data files are imported too).
function M.importFrom(newOverrides, oldPath, storePath, keys, label, write, deferStore)
  write = write or writeText
  local warnings = {}
  local stored, serr = M.readOverrideFile(storePath)
  if stored then
    local imported = {}
    for _, k in ipairs(keys) do
      if stored[k] ~= nil then imported[k] = stored[k] end
    end
    return imported, {}, warnings, false
  end
  if serr then
    warnings[#warnings + 1] = "the " .. label .. " import file did not load (" .. tostring(serr) .. "); ignored"
    return {}, {}, warnings, false
  end
  local old, oerr = M.readOverrideFile(oldPath)
  if not old then
    if oerr then
      warnings[#warnings + 1] = label .. "'s config.lua did not load (" .. tostring(oerr) .. "); nothing imported"
    end
    return {}, {}, warnings, true, M.storeText({}, oldPath)
  end
  local imported, names = {}, {}
  for _, k in ipairs(keys) do
    local v = old[k]
    if v ~= nil and (type(newOverrides) ~= "table" or newOverrides[k] == nil) then
      local bad = checkValue(k, v, M.SPECS[k])
      if bad then
        warnings[#warnings + 1] = label .. " " .. bad
      else
        imported[k] = v
        names[#names + 1] = k
      end
    end
  end
  local text = M.storeText(imported, oldPath)
  if not deferStore then
    local ok, werr = write(storePath, text)
    if not ok then
      warnings[#warnings + 1] = "could not save the imported " .. label .. " settings (" .. tostring(werr) .. ")"
    end
  end
  return imported, names, warnings, true, text
end

-- One-time import of aard-inveq's settings (M.importFrom).
-- Returns imported (table), messages (lines), warnings.
function M.importInveq(newOverrides, oldPath, storePath, write)
  local imported, names, warnings = M.importFrom(newOverrides, oldPath, storePath, M.INVEQ_KEYS,
    "aard-inveq", write)
  local messages = {}
  if #names > 0 then
    messages[#messages + 1] = "imported from aard-inveq-data/config.lua: " .. table.concat(names, ", ")
      .. " (kept in aard-scripts-data/inveq-import.lua; the old file is unchanged)"
  end
  return imported, messages, warnings
end

-- Defaults + the file at `path`. Returns cfg, warnings, loaded(bool),
-- messages, invclean. opts.inveqConfig / opts.importStore: the one-time
-- import of aard-inveq's settings (M.importInveq); opts.invcleanConfig /
-- opts.invcleanStore: aard-invclean's (M.importFrom with INVCLEAN_KEYS; the
-- glue prints one line for it together with the data files, aard.ic_import).
-- Both are applied under the new file. invclean = { names, firstTime,
-- storeText, warnings } (the caller writes storeText when firstTime).
function M.load(path, opts)
  opts = opts or {}
  local cfg = M.defaults()
  local overrides, err = M.readOverrideFile(path)
  local warnings, messages = {}, {}
  local invclean = { names = {}, firstTime = false }
  if opts.inveqConfig and opts.importStore then
    local imported, msgs, warns = M.importInveq(overrides, opts.inveqConfig, opts.importStore, opts.write)
    for _, w in ipairs(warns) do warnings[#warnings + 1] = w end
    for _, m in ipairs(msgs) do messages[#messages + 1] = m end
    for _, w in ipairs(M.apply(cfg, imported)) do warnings[#warnings + 1] = w end
  end
  if opts.invcleanConfig and opts.invcleanStore then
    local imported, names, warns, first, text = M.importFrom(overrides, opts.invcleanConfig,
      opts.invcleanStore, M.INVCLEAN_KEYS, "aard-invclean", opts.write, true)
    for _, w in ipairs(warns) do warnings[#warnings + 1] = w end
    for _, w in ipairs(M.apply(cfg, imported)) do warnings[#warnings + 1] = w end
    invclean = { names = names, firstTime = first, storeText = text, warnings = warns }
  end
  if overrides then
    for _, w in ipairs(M.apply(cfg, overrides)) do warnings[#warnings + 1] = w end
    return cfg, warnings, true, messages, invclean
  end
  if err then
    warnings[#warnings + 1] = "config.lua not loaded (" .. tostring(err) .. "); using the defaults"
    return cfg, warnings, false, messages, invclean
  end
  return cfg, warnings, false, messages, invclean
end

return M
