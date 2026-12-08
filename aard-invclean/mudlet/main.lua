-- aard-invclean Mudlet glue. Runs as the package's one Script item.
-- Adapted from aard-inveq's mudlet/main.lua.
--
-- tools/build.lua inserts the pure modules from src/invclean where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them: a
-- catch-all trigger, the `invclean` alias, timers, reading the settings file,
-- printing and cleanup. All logic lives in src/invclean.
--
-- READ-ONLY (Sessions 1 and 2): the only send() call is in the scanner's
-- transport below, and the scanner refuses every command but invdata,
-- invdata <id>, keyring data and invdetails <id> (invclean.scan.ALLOWED).
-- `invclean plan` is a dry run: it prints what rules would do, nothing more.
--
-- Everything created here is recorded in the global table `invclean` and
-- removed by invclean.teardown(), which runs:
--   * before this script runs again (profile reload, editing the script), and
--   * on sysUninstallPackage for this package.

-- 1. Remove what a previous run of this script created.
if type(invclean) == "table" and type(invclean.teardown) == "function" then
  pcall(invclean.teardown)
end
invclean = nil

local function forgetModules()
  for _, t in ipairs({ package.loaded, package.preload }) do
    local names = {}
    for name in pairs(t) do
      if type(name) == "string" and string.sub(name, 1, 9) == "invclean." then
        names[#names + 1] = name
      end
    end
    for _, name in ipairs(names) do t[name] = nil end
  end
end
forgetModules()

-- 2. The pure modules (package.preload["invclean.<name>"] = function ... end).
--@@PRELOADS@@

-- 3. Wiring.
local config = require("invclean.config")
local scan = require("invclean.scan")
local report = require("invclean.report")
local screen = require("invclean.screen")
local rulesmod = require("invclean.rules")
local cachemod = require("invclean.cache")
local plan = require("invclean.plan")

local HANDLER_USER = "invclean"

invclean = {
  version = "@@VERSION@@",
  config = config,
  debug = false,
  triggerIds = {},
  aliasIds = {},
  outputTimer = nil,
  outbox = {},
  handlers = {},   -- { name = ..., id = anonymous id or nil }
  configWarnings = {},
}

-- Optional settings file, outside the package folder so it survives upgrades:
--   <profile>/aard-invclean-data/config.lua   e.g.  return { keyWarnDays = 5 }
function invclean.dataDir()
  return getMudletHomeDir() .. "/aard-invclean-data"
end
function invclean.configPath() return invclean.dataDir() .. "/config.lua" end
function invclean.rulesPath() return invclean.dataDir() .. "/rules.lua" end
function invclean.cachePath() return invclean.dataDir() .. "/cache.lua" end

-- lfs (LuaFileSystem) ships with Mudlet; creates one folder level.
local function makeDataDir()
  if type(lfs) == "table" and type(lfs.mkdir) == "function" then
    pcall(lfs.mkdir, invclean.dataDir())
  end
end

do
  local ok, overrides, err = pcall(config.readOverrideFile, invclean.configPath())
  if not ok then
    invclean.configWarnings[#invclean.configWarnings + 1] = "config.lua: " .. tostring(overrides)
  elseif overrides then
    invclean.configWarnings = config.apply(config, overrides)
    invclean.configLoaded = true
  elseif err then
    invclean.configWarnings[#invclean.configWarnings + 1] = "config.lua not loaded: " .. tostring(err)
  end
end

local function clock()
  if getEpoch then return getEpoch() end
  return os.time()
end

-- Print now. Only from the alias: inside a trigger, echo() appends to the
-- line being processed, and if that line is then deleted the text goes too.
local function say(text)
  echo("[invclean] " .. tostring(text) .. "\n")
end

-- Print colored lines from invclean.report.build: fg()/echo() per segment.
local function printSegments(lines)
  for _, segs in ipairs(lines) do
    for _, sg in ipairs(segs) do
      if sg.color then fg(sg.color) end
      echo(sg.text)
      resetFormat()
    end
    echo("\n")
  end
end

-- Print once the current line is finished (from triggers and timers). An
-- entry is a string or a list of colored lines.
local function sayLater(entry)
  local self = invclean
  if type(entry) ~= "table" then entry = "[invclean] " .. tostring(entry) end
  self.outbox[#self.outbox + 1] = entry
  if self.outputTimer then return end
  self.outputTimer = tempTimer(0, function()
    if invclean ~= self then return end
    self.outputTimer = nil
    local queue = self.outbox
    self.outbox = {}
    echo("\n")
    for _, e in ipairs(queue) do
      if type(e) == "table" then printSegments(e) else echo(e .. "\n") end
    end
  end)
end

invclean.scanner = scan.new{
  send = function(cmd) send(cmd, false) end,
  timer = function(seconds, fn) return tempTimer(seconds, fn) end,
  cancelTimer = function(id) killTimer(id) end,
  clock = clock,
  config = config,
  onEvent = function(kind, text)
    if kind == "refused" then
      sayLater("refused to send '" .. tostring(text) .. "' (read-only)")
    elseif invclean and invclean.debug then
      sayLater("debug " .. kind .. ": " .. tostring(text))
    end
  end,
}

-- Remove `text` from the current line and keep the rest (a capture tag on
-- the prompt's line). selectString matches a plain substring and returns -1
-- when the text is not on the line.
local function stripFromLine(text)
  if selectString(text, 1) > -1 then
    replace("")
  end
  deselect()
end

-- Catch-all trigger body. Lines go to the capture machine only while it
-- wants them. invclean.screen decides what is hidden: captured lines, bare
-- prompts while busy, a capture tag sharing the prompt's line (the prompt
-- stays). A line with other text after the prompt is never touched.
function invclean.onLine()
  local current = line
  local consumed, hide = false, false
  if invclean.scanner:wantsLines() then
    consumed, hide = invclean.scanner:feed(current)
  end
  local action, text = screen.decide(current, {
    consumed = consumed,
    hide = hide,
    busy = invclean.scanner:isRunning(),
    debug = invclean.debug,
    promptPattern = config.promptPattern,
  })
  if action == "delete" then
    deleteLine()
  elseif action == "strip" then
    stripFromLine(text)
  end
end

-- The character's level from GMCP, or nil when GMCP is absent.
local function charLevel()
  local ok, lvl = pcall(function() return tonumber(gmcp.char.status.level) end)
  if ok then return lvl end
  return nil
end

-- The invdetails cache, loaded from disk on first use. Second result: a
-- warning when the file was unreadable (the cache then starts empty).
local function getCache()
  if invclean.detailsCache then return invclean.detailsCache end
  local ok, c, warn = pcall(cachemod.load, invclean.cachePath())
  if not ok then c, warn = cachemod.new(), "cache.lua unreadable, starting empty" end
  invclean.detailsCache = c
  return c, warn
end

local function saveCache()
  local c = invclean.detailsCache
  if not c then return end
  makeDataDir()
  local ok, err = c:save(invclean.cachePath(), clock())
  if not ok then sayLater("could not save the cache: " .. tostring(err)) end
end

-- Read the rules file (writing the template first when it is missing).
-- Returns the rules and a list of one-line messages.
local function loadRules()
  local msgs = {}
  makeDataDir()
  local wrote, err = rulesmod.ensureFile(invclean.rulesPath(), function(dir)
    if type(lfs) == "table" and lfs.mkdir then lfs.mkdir(dir) end
  end)
  if wrote then
    msgs[#msgs + 1] = "created " .. invclean.rulesPath() .. " from the template"
  elseif wrote == nil then
    msgs[#msgs + 1] = "could not write " .. invclean.rulesPath() .. ": " .. tostring(err)
  end
  local ok, r, msg, warnings = pcall(rulesmod.load, invclean.rulesPath())
  if not ok then
    r, msg, warnings = rulesmod.defaults(), "rules.lua could not be read, using defaults", nil
  end
  if msg then msgs[#msgs + 1] = msg end
  for _, w in ipairs(warnings or {}) do msgs[#msgs + 1] = "rules.lua: " .. w end
  return r, msgs
end

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

-- After a scan: invdetails for the items that need it and are not cached.
-- done(selection, deepResult or nil, notes) runs once (not when stopped).
local function runDeep(scanResult, rules, done)
  local c, warn = getCache()
  if warn then sayLater(warn) end
  local sel = plan.select(scanResult.inventory or {}, rules, c, config.deepMax)
  local function finished(deepResult)
    saveCache()
    if deepResult and deepResult.status == "stopped" then
      sayLater("stopped (" .. deepResult.fetched .. " of " .. deepResult.total
        .. " read and cached)")
      return
    end
    local notes = {}
    if deepResult and deepResult.status ~= "ok" then
      notes[#notes + 1] = string.format("deep scan %s after %d of %d: rerun to continue",
        deepResult.status, deepResult.fetched, deepResult.total)
      for _, e in ipairs(deepResult.errors) do notes[#notes + 1] = e end
    end
    if sel.left > 0 then
      notes[#notes + 1] = string.format(
        "%s still need details (deepMax %d): rerun to continue, cached items are skipped",
        plural(sel.left, "item"), config.deepMax)
    end
    done(sel, deepResult, notes)
  end
  if #sel.fetch == 0 then return finished(nil) end
  sayLater(string.format("deep scan: reading %s with invdetails (%d cached)",
    plural(#sel.fetch, "item"), sel.cached))
  local ok, why = invclean.scanner:deep(sel.fetch, {
    onItem = function(item, details) c:put(item, details, clock()) end,
  }, finished)
  if not ok then sayLater(why) end
end

-- Run the inventory scan, then fn(scanResult) unless stopped or failed.
local function scanThen(startText, fn)
  local ok, why = invclean.scanner:scan(function(result)
    invclean.lastScan = result
    if result.status == "stopped" then return sayLater("stopped") end
    if result.status ~= "ok" then
      return sayLater("scan " .. tostring(result.status) .. ": "
        .. table.concat(result.errors or {}, "; "))
    end
    fn(result)
  end)
  if ok then say(startText) else say(why) end
end

function invclean.deep()
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  scanThen("reading inventory, then invdetails for unkept items", function(result)
    runDeep(result, rules, function(sel, deepResult, notes)
      local read = deepResult and deepResult.fetched or 0
      sayLater(string.format("deep scan done: %d read, %d cached, %d needed details",
        read, sel.cached, sel.needed))
      for _, n in ipairs(notes) do sayLater(n) end
    end)
  end)
end

function invclean.plan(all)
  local rules, msgs = loadRules()
  invclean.lastRules = rules
  for _, m in ipairs(msgs) do say(m) end
  scanThen("planning (dry run): reading inventory, keyring, containers and invdetails",
    function(result)
      runDeep(result, rules, function(_, _, notes)
        local c = getCache()
        local model = plan.model(result, {
          rules = rules,
          lookup = function(item) return c:get(item) end,
          level = charLevel(),
          deepNotes = notes,
        })
        invclean.lastPlan = model
        local lines = plan.build(model, { all = all })
        invclean.lastReport = lines
        sayLater(lines)
      end)
    end)
end

function invclean.rulesInfo()
  local rules, msgs = loadRules()
  say("rules file: " .. invclean.rulesPath())
  for _, m in ipairs(msgs) do say(m) end
  for _, l in ipairs(rulesmod.summary(rules)) do say("  " .. l) end
end

local function ago(seconds)
  seconds = math.max(0, math.floor(seconds))
  if seconds < 120 then return seconds .. " s" end
  if seconds < 7200 then return math.floor(seconds / 60) .. " min" end
  if seconds < 172800 then return math.floor(seconds / 3600) .. " h" end
  return math.floor(seconds / 86400) .. " days"
end

function invclean.cacheInfo(rest)
  local c, warn = getCache()
  if warn then say(warn) end
  if rest == "clear" then
    c:clear()
    os.remove(invclean.cachePath())
    say("cache cleared: " .. invclean.cachePath())
    return
  end
  local oldest, newest = c:span()
  local age = "empty"
  if oldest then
    age = "newest " .. ago(clock() - newest) .. " old, oldest " .. ago(clock() - oldest) .. " old"
  end
  say(string.format("cache: %s, %s (%s)", plural(c:count(), "item"), invclean.cachePath(), age))
end

function invclean.start()
  local ok, why = invclean.scanner:scan(function(result)
    invclean.lastScan = result
    if result.status == "stopped" then
      sayLater("stopped")
      return
    end
    local model = report.model(result, config)
    invclean.lastModel = model
    local lines = report.build(model, config)
    invclean.lastReport = lines
    sayLater(lines)
  end)
  if ok then
    say("reading inventory, keyring and containers")
  else
    say(why)
  end
end

-- Alias body: "invclean <args>".
function invclean.command(args)
  args = string.gsub(args or "", "^%s+", "")
  args = string.gsub(args, "%s+$", "")
  local verb, rest = string.match(args, "^(%S*)%s*(.-)$")
  verb = string.lower(verb or "")
  if verb == "" then
    invclean.start()
  elseif verb == "deep" then
    invclean.deep()
  elseif verb == "plan" then
    invclean.plan(string.lower(rest) == "all")
  elseif verb == "rules" then
    invclean.rulesInfo()
  elseif verb == "cache" then
    invclean.cacheInfo(string.lower(rest))
  elseif verb == "stop" then
    if not invclean.scanner:stop() then say("nothing to stop") end
  elseif verb == "debug" then
    if rest == "on" then
      invclean.debug = true
    elseif rest == "off" then
      invclean.debug = false
    end
    say("debug " .. (invclean.debug and "on: captured lines stay on screen, sends and captures are echoed" or "off"))
  else
    for _, text in ipairs(report.HELP) do say(text) end
  end
end

-- Undo everything this script created. Safe to call twice.
function invclean.teardown()
  local self = invclean
  if not self then return end
  pcall(function() self.scanner:shutdown() end)
  if self.outputTimer then pcall(killTimer, self.outputTimer) end
  self.outputTimer = nil
  for _, id in ipairs(self.triggerIds) do pcall(killTrigger, id) end
  for _, id in ipairs(self.aliasIds) do pcall(killAlias, id) end
  self.triggerIds, self.aliasIds = {}, {}
  for _, h in ipairs(self.handlers) do
    if h.id then
      pcall(killAnonymousEventHandler, h.id)
    else
      pcall(deleteNamedEventHandler, HANDLER_USER, h.name)
    end
  end
  self.handlers = {}
  forgetModules()
  invclean = nil
end

local function onUninstall(_, name)
  if name == config.packageName and invclean then
    invclean.teardown()
  end
end

-- 4. Create the trigger, the alias and the uninstall handler.
invclean.triggerIds[#invclean.triggerIds + 1] =
  tempRegexTrigger("^", [[if invclean then invclean.onLine() end]])
invclean.aliasIds[#invclean.aliasIds + 1] = tempAlias([[^invclean(?:\s+(.*))?$]],
  [[if invclean then invclean.command(matches[2]) end]])
for _, w in ipairs(invclean.configWarnings) do say(w) end
if invclean.configLoaded then say("settings loaded from " .. invclean.configPath()) end

-- Named handler (user "invclean") where Mudlet has it, else an anonymous one.
if registerNamedEventHandler then
  registerNamedEventHandler(HANDLER_USER, "uninstall", "sysUninstallPackage", onUninstall)
  invclean.handlers[#invclean.handlers + 1] = { name = "uninstall" }
else
  invclean.handlers[#invclean.handlers + 1] = { name = "uninstall",
    id = registerAnonymousEventHandler("sysUninstallPackage", onUninstall) }
end
