-- aard-scripts Mudlet glue. Runs as the package's one Script item.
-- Adapted from aard-invclean's mudlet/main.lua.
--
-- tools/build.lua inserts the pure modules from src/aard where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them: a
-- catch-all trigger, the `aard` alias, timers, event handlers, the settings
-- file, printing and cleanup. All logic lives in src/aard (aard.engine).
--
-- SENDING: the only send() call is in gateSend() below, and it refuses
-- anything aard.sender.isAllowed rejects. Session A sends only invdata,
-- invdata <id>, eqdata, keyring data and invmon. Nothing changes the
-- character.
--
-- The global table is `aard`, marked with aard._package = "aard-scripts".
-- A global `aard` that is not ours is never overwritten: the package then
-- does nothing but print one line.
--
-- Everything created here is recorded in `aard` and removed by
-- aard.teardown(), which runs before this script runs again (profile reload,
-- editing the script) and on sysUninstallPackage for this package.

local PACKAGE = "aard-scripts"

-- 1. Refuse to clobber somebody else's `aard`; remove our previous run.
if aard ~= nil and not (type(aard) == "table" and aard._package == PACKAGE) then
  echo("\n[aard] aard-scripts NOT started: a global named 'aard' already exists and belongs to "
    .. "another script. Rename that script's global or uninstall aard-scripts.\n")
  return
end
if type(aard) == "table" and type(aard.teardown) == "function" then
  pcall(aard.teardown, false)
end
aard = nil

local function forgetModules()
  for _, t in ipairs({ package.loaded, package.preload }) do
    local names = {}
    for name in pairs(t) do
      if type(name) == "string" and string.sub(name, 1, 5) == "aard." then
        names[#names + 1] = name
      end
    end
    for _, name in ipairs(names) do t[name] = nil end
  end
end
forgetModules()

-- 2. The pure modules (package.preload["aard.<name>"] = function ... end).
--@@PRELOADS@@

-- 3. Wiring.
local configmod = require("aard.config")
local sender = require("aard.sender")
local engine = require("aard.engine")
local apimod = require("aard.api")
local text = require("aard.text")
local driftlog = require("aard.driftlog")

local HANDLER_USER = "aard"

aard = {
  _package = PACKAGE,
  version = "@@VERSION@@",
  triggerIds = {},
  aliasIds = {},
  handlers = {},
  timers = {},          -- live tempTimer ids created through the engine
  outputTimer = nil,
  outbox = {},
  refusedSends = {},
}

function aard.dataDir() return getMudletHomeDir() .. "/aard-scripts-data" end
function aard.configPath() return aard.dataDir() .. "/config.lua" end
function aard.driftPath() return aard.dataDir() .. "/drift.log" end

local function makeDataDir()
  if type(lfs) == "table" and type(lfs.mkdir) == "function" then
    pcall(lfs.mkdir, aard.dataDir())
  end
end

local config, configWarnings, configLoaded = configmod.load(aard.configPath())
aard.config = config

-- Seconds since the epoch, the same base as os.time() (fractions allowed).
local function clock()
  if getEpoch then return getEpoch() end
  return os.time()
end

-- Print now (from the alias only).
local function say(s)
  echo("[aard] " .. tostring(s) .. "\n")
end

-- Print once the current line is finished: text echoed from a trigger onto
-- a line that is then deleted would be lost.
local function sayLater(s)
  local self = aard
  if not self then return end
  self.outbox[#self.outbox + 1] = "[aard] " .. tostring(s)
  if self.outputTimer then return end
  self.outputTimer = tempTimer(0, function()
    if aard ~= self then return end
    self.outputTimer = nil
    local queue = self.outbox
    self.outbox = {}
    echo("\n")
    for _, e in ipairs(queue) do echo(e .. "\n") end
  end)
end

local function sayLines(lines)
  for _, l in ipairs(lines) do sayLater(l) end
end

-- THE ONE send() of this package. Only the allowlisted read commands pass.
local function gateSend(cmd)
  if not sender.isAllowed(cmd) then
    aard.refusedSends[#aard.refusedSends + 1] = cmd
    sayLater("refused to send '" .. tostring(cmd) .. "' (not an allowed command)")
    return false
  end
  send(cmd, false)
  return true
end
aard.gateSend = gateSend

-- One-shot timers, tracked so teardown can kill them.
local function timer(seconds, fn)
  local self = aard
  local id
  id = tempTimer(seconds, function()
    if self.timers then self.timers[id] = nil end
    if aard ~= self then return end
    fn()
  end)
  if id then self.timers[id] = true end
  return id
end
local function cancelTimer(id)
  if aard and aard.timers then aard.timers[id] = nil end
  pcall(killTimer, id)
end

aard.engine = engine.new{
  config = config,
  clock = clock,
  timer = timer,
  cancelTimer = cancelTimer,
  send = gateSend,
  say = sayLater,
  logSink = function(level, s) sayLater((level == "warn" and "warning: " or "debug: ") .. s) end,
  appendDrift = function(s)
    makeDataDir()
    local ok, err = driftlog.append(aard.driftPath(), s, config.driftLogMaxBytes)
    if not ok then sayLater("could not write drift.log: " .. tostring(err)) end
  end,
  -- aard-invclean's keep/sell/dispose stop on tag lines (see docs/formats.md).
  otherPackages = function() return { invclean = type(invclean) == "table" } end,
}
aard.api = apimod.new(aard.engine)

-- Cut `s` from the current line and keep the rest (selectString is a plain
-- substring match; -1 when absent).
local function stripFromLine(s)
  if selectString(s, 1) > -1 then replace("") end
  deselect()
end

-- Catch-all trigger body.
function aard.onLine()
  local d = aard.engine:feed(line)
  if d.action == "delete" then
    deleteLine()
  elseif d.action == "strip" then
    for _, s in ipairs(d.texts) do stripFromLine(s) end
  end
end

local function gmcpLevel()
  local ok, lvl = pcall(function() return tonumber(gmcp.char.status.level) end)
  if ok then return lvl end
  return nil
end

-- Commands -----------------------------------------------------------------

local function reportVerify(r)
  sayLines(text.verify(r))
end

function aard.command(args)
  local a = string.lower(string.match(args or "", "^%s*(.-)%s*$"))
  local e = aard.engine
  if a == "" or a == "help" then
    for _, l in ipairs(text.HELP) do say(l) end
  elseif a == "status" then
    for _, l in ipairs(text.status(e:status(), aard.version)) do say(l) end
  elseif a == "scan" then
    if e.job then return say("busy (" .. e.job.kind .. "); 'aard stop' aborts it") end
    say("scanning: invdata, eqdata, keyring data, then each bag")
    e:scan(function(ok, r)
      if ok then
        sayLater(text.scanDone(e.model:counts(), #r.sent))
      else
        sayLater("scan " .. tostring(r) .. "; the model was left unchanged")
      end
    end)
  elseif a == "verify" then
    if e.job then return say("busy (" .. e.job.kind .. "); 'aard stop' aborts it") end
    say(e.model:isSeeded() and not e.model.uncertain and "verifying: invdata"
      or "verifying: the model needs a full scan first")
    e:verify(reportVerify)
  elseif a == "invmon on" or a == "invmon off" then
    local want = string.match(a, "(%a+)$")
    e:setInvmon(want, function(ok, state, why)
      sayLater("invmon " .. (ok and "is " or "not changed: ") .. text.invmonState(e:status())
        .. (ok and "" or (" (" .. tostring(why) .. ")")))
    end)
  elseif a == "invmon" or a == "invmon status" then
    say("invmon: " .. text.invmonState(e:status()))
  elseif a == "stop" then
    say(e:stop() and "stopped; the model was left as it was" or "nothing to stop")
  elseif a == "debug on" or a == "debug off" then
    e.log.debug = (a == "debug on")
    say("debug " .. (e.log.debug and "on: tags and blocks stay on screen, sends and events are echoed" or "off"))
  elseif a == "events" then
    for _, l in ipairs(text.events(e.invmon:recent(20))) do say(l) end
  else
    say("unknown command '" .. a .. "'; aard help lists the commands")
  end
end

-- Cleanup ------------------------------------------------------------------

-- Undo everything this script created. uninstalling = true also turns the
-- invmon tags off when this package turned them on, so they never reach the
-- screen without the trigger that hides them. Safe to call twice.
function aard.teardown(uninstalling)
  local self = aard
  if not self or self._package ~= PACKAGE then return end
  if uninstalling and self.engine and self.engine.toggle.state == "on" then
    pcall(gateSend, "invmon")
  end
  pcall(function() self.engine:shutdown() end)
  for id in pairs(self.timers or {}) do pcall(killTimer, id) end
  self.timers = {}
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
  aard = nil
end

-- 4. Trigger, alias, event handlers.
aard.triggerIds[#aard.triggerIds + 1] = tempRegexTrigger("^", [[if aard and aard.onLine then aard.onLine() end]])
aard.aliasIds[#aard.aliasIds + 1] = tempAlias([[^aard(?:\s+(.*))?$]],
  [[if aard and aard.command then aard.command(matches[2]) end]])

local function handle(name, event, fn)
  if registerNamedEventHandler then
    registerNamedEventHandler(HANDLER_USER, name, event, fn)
    aard.handlers[#aard.handlers + 1] = { name = name }
  else
    aard.handlers[#aard.handlers + 1] = { name = name, id = registerAnonymousEventHandler(event, fn) }
  end
end

handle("uninstall", "sysUninstallPackage", function(_, name)
  if name == PACKAGE and aard then aard.teardown(true) end
end)
-- Mudlet stores the GMCP message in the gmcp table, then raises the event.
handle("level", "gmcp.char.status", function()
  if aard then aard.engine:setCharLevel(gmcpLevel()) end
end)
handle("disconnect", "sysDisconnectionEvent", function()
  if aard then aard.engine:disconnected() end
end)

for _, w in ipairs(configWarnings) do say(w) end
if configLoaded then say("settings loaded from " .. aard.configPath()) end
if gmcpLevel() then aard.engine:setCharLevel(gmcpLevel()) end
