-- aard-scripts Mudlet glue. Runs as the package's one Script item.
-- Adapted from aard-invclean's mudlet/main.lua.
--
-- tools/build.lua inserts the pure modules from src/aard where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them: a
-- catch-all trigger, the `aard` alias, timers, event handlers, the settings
-- file, printing and cleanup. All logic lives in src/aard (aard.engine).
--
-- SENDING: the only send() call is in gateSend() below. It passes the
-- read-only forms of aard.sender.isAllowed (invdata, invdata <id>, eqdata,
-- keyring data, invmon, wearable, compare <slot> wearable, invdetails <id>)
-- and ONE mutating form, the eqcheck report's [wear] link (`wear <id>` /
-- `wear <id> <slot>`), only when the caller says purpose "wear": that is
-- aard.eq's wearClick, after a verify and its checks (aard.sender).
--
-- eqcheck (Session B): the eq module (aard.eq) defines the `eqcheck` and
-- `inveq` aliases and the global `inveq` (marked inveq._package =
-- "aard-scripts"), a compatibility shim of aard-inveq's API for
-- aard-invclean (to be removed in Session C/D). It does NOT load while the
-- old aard-inveq is installed (its own global `inveq` exists): one line says
-- so, and the old eqcheck keeps working.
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
local eqmod = require("aard.eq")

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
function aard.recordingsDir() return aard.dataDir() .. "/recordings" end
function aard.inveqConfigPath() return getMudletHomeDir() .. "/aard-inveq-data/config.lua" end
function aard.importPath() return aard.dataDir() .. "/inveq-import.lua" end

local function makeDataDir()
  if type(lfs) == "table" and type(lfs.mkdir) == "function" then
    pcall(lfs.mkdir, aard.dataDir())
  end
end

local function writeText(path, s)
  makeDataDir()
  local f, err = io.open(path, "w")
  if not f then return false, err end
  f:write(s)
  f:close()
  return true
end

-- Defaults, the one-time import of aard-inveq's settings (never written
-- back to its file), then <profile>/aard-scripts-data/config.lua.
local config, configWarnings, configLoaded, configMessages = configmod.load(aard.configPath(),
  { inveqConfig = aard.inveqConfigPath(), importStore = aard.importPath(), write = writeText })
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

-- Print colored lines (aard.eq_report segments): fg()/echo() per segment,
-- echoLink() for a [wear] link, whose click runs aard.eqWear(n): the checks
-- in aard.eq.wearClick, then the gate. Nothing is sent before a click.
local function printSegments(lines)
  for _, segs in ipairs(lines) do
    for _, sg in ipairs(segs) do
      if sg.color then fg(sg.color) end
      if sg.link and sg.linkId then
        echoLink(sg.text, string.format("if aard and aard.eqWear then aard.eqWear(%d) end", sg.linkId),
          sg.hint or sg.link, true)
      else
        echo(sg.text)
      end
      resetFormat()
    end
    echo("\n")
  end
end

-- Print once the current line is finished: text echoed from a trigger onto
-- a line that is then deleted would be lost. An entry is a string (one
-- line, with `prefix`, default "[aard] ") or a list of colored lines.
local function queue(entry)
  local self = aard
  if not self then return end
  self.outbox[#self.outbox + 1] = entry
  if self.outputTimer then return end
  self.outputTimer = tempTimer(0, function()
    if aard ~= self then return end
    self.outputTimer = nil
    local q = self.outbox
    self.outbox = {}
    echo("\n")
    for _, e in ipairs(q) do
      if type(e) == "table" then printSegments(e) else echo(e .. "\n") end
    end
  end)
end

local function sayLater(s)
  queue("[aard] " .. tostring(s))
end

local function sayLines(lines)
  for _, l in ipairs(lines) do sayLater(l) end
end

-- THE ONE send() of this package. The allowlisted read commands pass; the
-- [wear] link's command passes only with purpose "wear" (aard.eq.wearClick,
-- after its verify and checks). Everything else is refused.
local function gateSend(cmd, purpose)
  local ok
  if purpose == "wear" then ok = sender.isWear(cmd) else ok = sender.isAllowed(cmd) end
  if not ok then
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

-- eqcheck -------------------------------------------------------------------

-- aard-inveq's own global: present and not ours means the old package is
-- installed (whichever loaded first).
local function oldInveqPresent()
  return type(inveq) == "table" and inveq._package ~= PACKAGE
end

local function gmcpLevel()
  local ok, lvl = pcall(function() return tonumber(gmcp.char.status.level) end)
  if ok then return lvl end
  return nil
end

-- aard-inveq's level lookup: GMCP char.status / char.base (either case).
local function characterLevel()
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
  if tonumber(config.characterLevel) then
    return tonumber(config.characterLevel), "config.characterLevel"
  end
  return nil, "unknown"
end
aard.characterLevel = characterLevel

-- eq output: "[inveq] ..." as aard-inveq printed it (same text for the same
-- data); now = true from an alias (echo at once), else after the line.
local function eqSay(s, now)
  local line = "[inveq] " .. tostring(s)
  if now then echo(line .. "\n") else queue(line) end
end

aard.COEXIST_LINE = "aard-inveq is installed: uninstall it to use the built-in eqcheck; the old eqcheck keeps working"

-- The eq module is off (the old package is there). Print the line once and
-- remove our eqcheck/inveq aliases so only the old ones answer.
function aard.eqOff()
  local self = aard
  if not self then return end
  if self.eq then
    pcall(function() self.eq:shutdown() end)
    self.eq = nil
  end
  for _, id in ipairs(self.eqAliasIds or {}) do pcall(killAlias, id) end
  self.eqAliasIds = {}
  if type(inveq) == "table" and inveq._package == PACKAGE then inveq = nil end
  if not self.coexistSaid then
    self.coexistSaid = true
    sayLater(aard.COEXIST_LINE)
  end
end

-- Whether eq may act now; switches it off if the old package appeared.
local function eqActive()
  if not aard or not aard.eq then return false end
  if oldInveqPresent() or inveq ~= aard.inveqShim then
    aard.eqOff()
    return false
  end
  return true
end
aard.eqActive = eqActive

aard.eqAliasIds = {}
if oldInveqPresent() then
  aard.eqOff()
else
  aard.eq = eqmod.new{
    engine = aard.engine, config = config, clock = clock, timer = timer, cancelTimer = cancelTimer,
    send = gateSend, say = eqSay, print = queue, characterLevel = characterLevel, now = os.time,
    writeRecording = function(name, s)
      makeDataDir()
      if type(lfs) == "table" and type(lfs.mkdir) == "function" then pcall(lfs.mkdir, aard.recordingsDir()) end
      local path = aard.recordingsDir() .. "/" .. name
      local ok, err = writeText(path, s)
      if not ok then return nil, err end
      return path
    end,
  }
  -- The compatibility shim of aard-inveq's API (aard-invclean 0.5.x uses
  -- it). No teardown function on purpose: aard-inveq's script calls
  -- inveq.teardown() of whatever `inveq` it finds.
  aard.inveqShim = { _package = PACKAGE, api = aard.eq.api.public }
  inveq = aard.inveqShim
end

-- [wear] link clicks (echoLink in printSegments).
function aard.eqWear(n)
  if not eqActive() then return end
  aard.eq:wearClick(n)
end

-- The eqcheck alias.
function aard.eqcheck(args)
  if not eqActive() then return end
  aard.eq:eqcheck(args)
end

local function levelLine()
  local level, source = characterLevel()
  return "character level: " .. tostring(level or "unknown") .. " (" .. source .. ")"
end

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
    local eqStopped = aard.eq and aard.eq:stop() or false
    local stopped = e:stop() or eqStopped
    say(stopped and "stopped; the model was left as it was" or "nothing to stop")
  elseif a == "level" then
    say(levelLine())
  elseif string.match(a, "^record") then
    if not eqActive() then return say("aard record: eqcheck is off while aard-inveq is installed") end
    local cmd = string.match(args or "", "^%s*[Rr][Ee][Cc][Oo][Rr][Dd]%s*(.-)%s*$")
    aard.eq:record(cmd)
  elseif a == "debug on" or a == "debug off" then
    e.log.debug = (a == "debug on")
    say("debug " .. (e.log.debug and "on: tags and blocks stay on screen, sends and events are echoed" or "off"))
  elseif a == "events" then
    for _, l in ipairs(text.events(e.invmon:recent(20))) do say(l) end
  else
    say("unknown command '" .. a .. "'; aard help lists the commands")
  end
end

-- The old inveq commands, as thin aliases onto the new ones.
function aard.inveqCommand(args)
  if not eqActive() then return end
  args = string.gsub(args or "", "^%s+", "")
  args = string.gsub(args, "%s+$", "")
  local verb, rest = string.match(args, "^(%S*)%s*(.-)$")
  verb = string.lower(verb or "")
  local q = aard.eq
  if verb == "scan" then
    q:scanCommand(rest == "refresh")
  elseif verb == "stop" then
    local any = q:stop()
    if aard.engine:stop() then any = true end
    if not any then eqSay("nothing to stop", true) end
  elseif verb == "debug" then
    if rest == "on" then aard.engine.log.debug = true elseif rest == "off" then aard.engine.log.debug = false end
    eqSay("debug " .. (aard.engine.log.debug and "on: captured lines stay on screen" or "off"), true)
  elseif verb == "level" then
    eqSay(levelLine(), true)
  elseif verb == "record" then
    if rest == "" then eqSay("usage: inveq record <command>", true) else q:record(rest) end
  else
    for _, l in ipairs(require("aard.eq_report").HELP) do eqSay(l, true) end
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
  if self.eq then pcall(function() self.eq:shutdown() end) end
  self.eq = nil
  if type(inveq) == "table" and inveq._package == PACKAGE then inveq = nil end
  pcall(function() self.engine:shutdown() end)
  for id in pairs(self.timers or {}) do pcall(killTimer, id) end
  self.timers = {}
  if self.outputTimer then pcall(killTimer, self.outputTimer) end
  self.outputTimer = nil
  for _, id in ipairs(self.triggerIds) do pcall(killTrigger, id) end
  for _, id in ipairs(self.aliasIds) do pcall(killAlias, id) end
  for _, id in ipairs(self.eqAliasIds or {}) do pcall(killAlias, id) end
  self.triggerIds, self.aliasIds, self.eqAliasIds = {}, {}, {}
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
if aard.eq then
  aard.eqAliasIds[#aard.eqAliasIds + 1] = tempAlias([[^eqcheck(?:\s+(.*))?$]],
    [[if aard and aard.eqcheck then aard.eqcheck(matches[2]) end]])
  aard.eqAliasIds[#aard.eqAliasIds + 1] = tempAlias([[^inveq(?:\s+(.*))?$]],
    [[if aard and aard.inveqCommand then aard.inveqCommand(matches[2]) end]])
end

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
  if not aard then return end
  aard.engine:setCharLevel(gmcpLevel())
  if aard.eq then
    -- The reminder reads the level as aard-inveq did (char.status or char.base).
    local hint = aard.eq:onLevel((characterLevel()))
    if hint and eqActive() then eqSay(hint) end
  end
end)
handle("disconnect", "sysDisconnectionEvent", function()
  if aard then aard.engine:disconnected() end
end)
-- A new connection: the next level is a login, not a level-up; the
-- character may be another one (the wearable table is re-read).
handle("connect", "sysConnectionEvent", function()
  if aard and aard.eq then aard.eq:connected() end
end)

for _, w in ipairs(configWarnings) do say(w) end
for _, m in ipairs(configMessages or {}) do say(m) end
if configLoaded then say("settings loaded from " .. aard.configPath()) end
if gmcpLevel() then aard.engine:setCharLevel(gmcpLevel()) end
if aard.eq then aard.eq.levelWatch:update((characterLevel())) end
