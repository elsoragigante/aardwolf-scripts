-- aard-inveq Mudlet glue. Runs as the package's one Script item.
--
-- tools/build.lua inserts the pure modules from src/inveq where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them:
-- a catch-all trigger, one alias, timers, file writing and cleanup.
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
  handler = nil,
}

local function clock()
  if getEpoch then return getEpoch() end
  return os.time()
end

-- Print now. Only from the alias: inside a trigger, echo() appends to the
-- line being processed, and if that line is then deleted the text goes too.
local function say(text)
  echo("[inveq] " .. tostring(text) .. "\n")
end

-- Print once the current line is finished (from triggers and timers). Lines
-- queued in one go come out together, after a newline, since the game's
-- prompt usually has none.
local function sayLater(text)
  local self = inveq
  self.outbox[#self.outbox + 1] = "[inveq] " .. tostring(text)
  if self.outputTimer then return end
  self.outputTimer = tempTimer(0, function()
    if inveq ~= self then return end
    self.outputTimer = nil
    local lines = self.outbox
    self.outbox = {}
    echo("\n" .. table.concat(lines, "\n") .. "\n")
  end)
end

inveq.scanner = scan.new{
  send = function(cmd) send(cmd, false) end,
  timer = function(seconds, fn) return tempTimer(seconds, fn) end,
  cancelTimer = function(id) killTimer(id) end,
  clock = clock,
  config = config,
}

-- Catch-all trigger body. Lines go to the capture machine only while it
-- wants them; a line containing the prompt is never deleted.
function inveq.onLine()
  local current = line
  local rec = inveq.recording
  if rec and rec:isActive() and rec:feed(current) then
    inveq.finishRecording()
  end
  if inveq.scanner:wantsLines() then
    local _, hide = inveq.scanner:feed(current)
    if hide and not inveq.debug
      and not string.find(current, config.promptPattern) then
      deleteLine()
    end
  end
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
  if self.recording then self.recording:cancel() end
  self.recording = nil
  if self.recordTimer then pcall(killTimer, self.recordTimer) end
  self.recordTimer = nil
  if self.outputTimer then pcall(killTimer, self.outputTimer) end
  self.outputTimer = nil
  for _, id in ipairs(self.triggerIds) do pcall(killTrigger, id) end
  for _, id in ipairs(self.aliasIds) do pcall(killAlias, id) end
  self.triggerIds, self.aliasIds = {}, {}
  if self.handler == "named" then
    pcall(deleteNamedEventHandler, HANDLER_USER, "uninstall")
  elseif self.handler then
    pcall(killAnonymousEventHandler, self.handler)
  end
  self.handler = nil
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
if registerNamedEventHandler then
  registerNamedEventHandler(HANDLER_USER, "uninstall", "sysUninstallPackage", onUninstall)
  inveq.handler = "named"
else
  inveq.handler = registerAnonymousEventHandler("sysUninstallPackage", onUninstall)
end
