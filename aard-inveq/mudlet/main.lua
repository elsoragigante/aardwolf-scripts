-- aard-inveq Mudlet glue. Runs as the package's one Script item.
--
-- tools/build.lua inserts the pure modules from src/inveq where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them:
-- a catch-all trigger, two aliases (inveq, eqcheck), timers, file
-- reading/writing, printing, cleanup, and the public read-only API
-- inveq.api (docs/api.md) that other packages may call.
-- All logic lives in src/inveq.
--
-- Everything created here is recorded in the global table `inveq` and removed
-- by inveq.teardown(), which runs:
--   * before this script runs again (profile reload, editing the script), and
--   * on sysUninstallPackage for this package.

-- 1. Remove what a previous run of this script created.
if type(inveq) == "table" and type(inveq.teardown) == "function" then
  pcall(inveq.teardown)
end
inveq = nil

local function forgetModules()
  for _, t in ipairs({ package.loaded, package.preload }) do
    local names = {}
    for name in pairs(t) do
      if type(name) == "string" and string.sub(name, 1, 6) == "inveq." then
        names[#names + 1] = name
      end
    end
    for _, name in ipairs(names) do t[name] = nil end
  end
end
forgetModules()

-- 2. The pure modules (package.preload["inveq.<name>"] = function ... end).
--@@PRELOADS@@

-- 3. Wiring.
local config = require("inveq.config")
local scan = require("inveq.scan")
local recorder = require("inveq.recorder")
local report = require("inveq.report")
local analyze = require("inveq.analyze")
local deep = require("inveq.deep")
local screen = require("inveq.screen")
local levelwatch = require("inveq.levelwatch")
local apimod = require("inveq.api")

local HANDLER_USER = "inveq"

inveq = {
  version = "@@VERSION@@",
  config = config,
  debug = false,
  triggerIds = {},
  aliasIds = {},
  recordTimer = nil,
  outputTimer = nil,
  outbox = {},
  handlers = {},   -- { name = ..., id = anonymous id or nil }
  levelWatch = levelwatch.new(),
  configWarnings = {},
}

-- Optional settings file, outside the package folder so it survives upgrades:
--   <profile>/aard-inveq-data/config.lua   e.g.  return { minDiff = 5, links = true }
function inveq.configPath()
  return getMudletHomeDir() .. "/aard-inveq-data/config.lua"
end

do
  local ok, overrides, err = pcall(config.readOverrideFile, inveq.configPath())
  if not ok then
    inveq.configWarnings[#inveq.configWarnings + 1] = "config.lua: " .. tostring(overrides)
  elseif overrides then
    inveq.configWarnings = config.apply(config, overrides)
    inveq.configLoaded = true
  elseif err then
    inveq.configWarnings[#inveq.configWarnings + 1] = "config.lua not loaded: " .. tostring(err)
  end
end

local function clock()
  if getEpoch then return getEpoch() end
  return os.time()
end

-- Print now. Only from the alias: inside a trigger, echo() appends to the
-- line being processed, and if that line is then deleted the text goes too.
local function say(text)
  echo("[inveq] " .. tostring(text) .. "\n")
end

-- Print colored lines from inveq.report.build: fg()/echo() per segment,
-- echoLink() for a link (its command runs only when clicked).
local function printSegments(lines)
  for _, segs in ipairs(lines) do
    for _, sg in ipairs(segs) do
      if sg.color then fg(sg.color) end
      if sg.link then
        echoLink(sg.text, string.format("send(%q, false)", sg.link), sg.hint or sg.link, true)
      else
        echo(sg.text)
      end
      resetFormat()
    end
    echo("\n")
  end
end

-- Print once the current line is finished (from triggers and timers). Lines
-- queued in one go come out together, after a newline, since the game's
-- prompt usually has none. An entry is a string or a list of colored lines.
local function sayLater(entry)
  local self = inveq
  if type(entry) ~= "table" then entry = "[inveq] " .. tostring(entry) end
  self.outbox[#self.outbox + 1] = entry
  if self.outputTimer then return end
  self.outputTimer = tempTimer(0, function()
    if inveq ~= self then return end
    self.outputTimer = nil
    local queue = self.outbox
    self.outbox = {}
    echo("\n")
    for _, e in ipairs(queue) do
      if type(e) == "table" then printSegments(e) else echo(e .. "\n") end
    end
  end)
end

inveq.scanner = scan.new{
  send = function(cmd) send(cmd, false) end,
  timer = function(seconds, fn) return tempTimer(seconds, fn) end,
  cancelTimer = function(id) killTimer(id) end,
  clock = clock,
  config = config,
}
inveq.deep = deep.new{ scanner = inveq.scanner, config = config }

-- The public API (docs/api.md): the eqcheck scan and analysis without the
-- report. Other packages call inveq.api.getCandidates through pcall.
inveq.apiState = apimod.new{
  isBusy = function() return inveq ~= nil and inveq.isBusy() end,
  scan = function(onDone)
    if not inveq then return false, "not loaded" end
    if inveq.recording then return false, "a scan is already running" end
    return inveq.scanner:scan({}, function(result)
      if inveq then inveq.lastApiScan = result end
      onDone(result)
    end)
  end,
  stop = function() if inveq then inveq.scanner:stop() end end,
  analyze = function(result) return analyze.analyze(result, config) end,
  timer = function(seconds, fn) return tempTimer(seconds, fn) end,
  cancelTimer = function(id) killTimer(id) end,
  clock = clock,
  now = os.time,
}
inveq.api = inveq.apiState.public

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
-- wants them. inveq.screen decides what is hidden: captured lines, bare
-- prompts while busy, a capture tag sharing the prompt's line (the prompt
-- stays). A line with other text after the prompt is never touched.
function inveq.onLine()
  local current = line
  local rec = inveq.recording
  if rec and rec:isActive() and rec:feed(current) then
    inveq.finishRecording()
  end
  local consumed, hide = false, false
  if inveq.scanner:wantsLines() then
    consumed, hide = inveq.scanner:feed(current)
  end
  local action, text = screen.decide(current, {
    consumed = consumed,
    hide = hide,
    busy = inveq.isBusy(),
    debug = inveq.debug,
    promptPattern = config.promptPattern,
  })
  if action == "delete" then
    deleteLine()
  elseif action == "strip" then
    stripFromLine(text)
  end
end

-- True while a scan, an eqcheck deep lookup or a recording is running.
function inveq.isBusy()
  return inveq.scanner:isRunning()
    or (inveq.recording ~= nil and inveq.recording:isActive())
end

function inveq.recordingsDir()
  return getMudletHomeDir() .. "/aard-inveq-data/recordings"
end

local function stopRecordTimer()
  if inveq.recordTimer then
    killTimer(inveq.recordTimer)
    inveq.recordTimer = nil
  end
end

function inveq.finishRecording()
  local rec = inveq.recording
  if not rec then return end
  inveq.recording = nil
  stopRecordTimer()
  if #rec.lines == 0 then
    sayLater("record: no output captured (" .. rec.status .. ")")
    return
  end
  local base = getMudletHomeDir() .. "/aard-inveq-data"
  if lfs and lfs.mkdir then
    lfs.mkdir(base)
    lfs.mkdir(inveq.recordingsDir())
  end
  local path = inveq.recordingsDir() .. "/"
    .. recorder.fileName(os.date("%Y%m%d-%H%M%S"), rec.command)
  local f, err = io.open(path, "w")
  if not f then
    sayLater("record: could not write " .. path .. ": " .. tostring(err))
    return
  end
  f:write(rec:text())
  f:close()
  sayLater(string.format("record: %d line%s (%s) saved to %s", #rec.lines,
    #rec.lines == 1 and "" or "s", rec.status, path))
end

function inveq.startRecording(command)
  if inveq.recording or inveq.scanner:isRunning() then
    say("busy: a scan or recording is running (inveq stop)")
    return
  end
  local rec = recorder.new{
    clock = clock,
    idle = config.recordIdle,
    max = config.recordMax,
    promptPattern = config.promptPattern,
  }
  inveq.recording = rec
  rec:start(command)
  inveq.recordTimer = tempTimer(0.25, function()
    if inveq and inveq.recording == rec and rec:tick(clock()) then
      inveq.finishRecording()
    end
  end, true)
  say("recording: " .. command)
  send(command, false)
end

function inveq.startScan(refresh)
  if inveq.recording then
    say("busy: a recording is running (inveq stop)")
    return
  end
  local ok, why = inveq.scanner:scan({ refresh = refresh }, function(result)
    inveq.lastScan = result
    for _, text in ipairs(report.summary(result)) do sayLater(text) end
  end)
  if ok then
    say("scan started")
  else
    say(why)
  end
end

-- Character level for eqcheck deep: Aardwolf's GMCP char.status.level (or
-- char.base.level), else config.characterLevel. Returns level, source.
local function gmcpLevel()
  local paths = {
    { "char", "status", "level" }, { "Char", "Status", "level" },
    { "char", "base", "level" }, { "Char", "Base", "level" },
  }
  for _, path in ipairs(paths) do
    local ok, v = pcall(function()
      local t = gmcp
      for _, k in ipairs(path) do t = t[k] end
      return t
    end)
    if ok and tonumber(v) then return tonumber(v), "gmcp." .. table.concat(path, ".") end
  end
  return nil
end

function inveq.characterLevel()
  local level, source = gmcpLevel()
  if level then return level, source end
  if tonumber(config.characterLevel) then
    return tonumber(config.characterLevel), "config.characterLevel"
  end
  return nil, "unknown"
end

local function printReport(analysis, scanResult, deepResult)
  local lines = report.build(analysis, scanResult, deepResult, config)
  inveq.lastReport = lines
  sayLater(lines)
end

-- eqcheck: scan, analyze, print. With deep: invdetails lookups first for the
-- empty slots no compare table covers.
function inveq.eqcheck(args)
  args = string.lower(string.gsub(args or "", "^%s*(.-)%s*$", "%1"))
  if args ~= "" and args ~= "deep" then
    say("usage: eqcheck [deep]")
    return
  end
  local wantDeep = (args == "deep")
  if inveq.recording then
    say("busy: a recording is running (inveq stop)")
    return
  end
  local ok, why = inveq.scanner:scan({}, function(result)
    inveq.lastScan = result
    if result.status ~= "ok" then
      sayLater("eqcheck: scan " .. tostring(result.status))
      for _, e in ipairs(result.errors or {}) do sayLater("error: " .. e) end
      return
    end
    local analysis = analyze.analyze(result, config)
    inveq.lastAnalysis = analysis
    inveq.apiState:remember(analysis, result.errors)
    inveq.lastDeep = nil
    if not (wantDeep and #analysis.unchecked > 0) then
      printReport(analysis, result, nil)
      return
    end
    local level = inveq.characterLevel()
    local started, err = inveq.deep:run({
      unchecked = analysis.unchecked,
      invdata = result.invdata,
      level = level,
      onProgress = function(done, total)
        sayLater(string.format("eqcheck deep: %d of %d items", done, total))
      end,
    }, function(deepResult)
      inveq.lastDeep = deepResult
      if deepResult.status == "stopped" then
        sayLater("eqcheck deep: stopped")
        return
      end
      printReport(analysis, result, deepResult)
    end)
    if started then
      sayLater(string.format("eqcheck deep: looking up %d carried items for %s",
        #deep.itemsToCheck(result.invdata, config.deepTypes),
        table.concat(analyze.uncheckedSlots(analysis), ", ")))
    else
      sayLater("eqcheck deep: " .. tostring(err))
      printReport(analysis, result, nil)
    end
  end)
  if ok then
    say(wantDeep and "eqcheck deep: scanning" or "eqcheck: scanning")
  else
    say(why)
  end
end

function inveq.stop()
  local any = false
  if inveq.recording then
    inveq.recording:cancel()
    inveq.finishRecording()
    any = true
  end
  if inveq.scanner:stop() then any = true end
  if not any then say("nothing to stop") end
end

-- Alias body: "inveq <args>".
function inveq.command(args)
  args = string.gsub(args or "", "^%s+", "")
  args = string.gsub(args, "%s+$", "")
  local verb, rest = string.match(args, "^(%S*)%s*(.-)$")
  verb = string.lower(verb or "")
  if verb == "scan" then
    inveq.startScan(rest == "refresh")
  elseif verb == "stop" then
    inveq.stop()
  elseif verb == "debug" then
    if rest == "on" then
      inveq.debug = true
    elseif rest == "off" then
      inveq.debug = false
    end
    say("debug " .. (inveq.debug and "on: captured lines stay on screen" or "off"))
  elseif verb == "level" then
    local level, source = inveq.characterLevel()
    say("character level: " .. tostring(level or "unknown") .. " (" .. source .. ")")
  elseif verb == "record" then
    if rest == "" then
      say("usage: inveq record <command>")
    else
      inveq.startRecording(rest)
    end
  else
    for _, text in ipairs(report.HELP) do say(text) end
  end
end

-- Undo everything this script created. Safe to call twice.
function inveq.teardown()
  local self = inveq
  if not self then return end
  pcall(function() self.scanner:shutdown() end)
  pcall(function() self.apiState:shutdown() end)
  if self.recording then self.recording:cancel() end
  self.recording = nil
  if self.recordTimer then pcall(killTimer, self.recordTimer) end
  self.recordTimer = nil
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
  inveq = nil
end

local function onUninstall(_, name)
  if name == config.packageName and inveq then
    inveq.teardown()
  end
end

-- 4. Create the trigger, the alias and the uninstall handler.
inveq.triggerIds[#inveq.triggerIds + 1] = tempRegexTrigger("^", [[if inveq then inveq.onLine() end]])
inveq.aliasIds[#inveq.aliasIds + 1] = tempAlias([[^inveq(?:\s+(.*))?$]],
  [[if inveq then inveq.command(matches[2]) end]])
inveq.aliasIds[#inveq.aliasIds + 1] = tempAlias([[^eqcheck(?:\s+(.*))?$]],
  [[if inveq then inveq.eqcheck(matches[2]) end]])
for _, w in ipairs(inveq.configWarnings) do say(w) end
if inveq.configLoaded then say("settings loaded from " .. inveq.configPath()) end

-- Level-up reminder. Mudlet stores a GMCP message in the gmcp table, then
-- raises gmcp.char and gmcp.char.status (the server's case: Aardwolf sends
-- lowercase). The level known at load time (a reinstall while logged in) and
-- the first one after connecting (login) are only remembered.
local function onCharStatus()
  if not inveq then return end
  local text = inveq.levelWatch:update(gmcpLevel())
  if text and config.levelHint then sayLater(text) end
end

local function onConnect()
  if inveq then inveq.levelWatch:reset() end
end

inveq.levelWatch:update(gmcpLevel())

-- Named handlers (user "inveq") where Mudlet has them, else anonymous ones.
local function handle(name, event, fn)
  if registerNamedEventHandler then
    registerNamedEventHandler(HANDLER_USER, name, event, fn)
    inveq.handlers[#inveq.handlers + 1] = { name = name }
  else
    inveq.handlers[#inveq.handlers + 1] = { name = name,
      id = registerAnonymousEventHandler(event, fn) }
  end
end
handle("uninstall", "sysUninstallPackage", onUninstall)
handle("level", "gmcp.char.status", onCharStatus)
handle("connect", "sysConnectionEvent", onConnect)
