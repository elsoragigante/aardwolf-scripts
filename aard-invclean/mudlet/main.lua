-- aard-invclean Mudlet glue. Runs as the package's one Script item.
-- Adapted from aard-inveq's mudlet/main.lua.
--
-- tools/build.lua inserts the pure modules from src/invclean where the
-- @@PRELOADS@@ marker below is. This file only wires Mudlet to them: a
-- catch-all trigger, the `invclean` alias, timers, reading the settings file,
-- printing and cleanup. All logic lives in src/invclean.
--
-- SENDING (Session 3): the only send() call is in gateSend() below. Both the
-- scanner (read-only: invdata, invdata <id>, keyring data, invdetails <id>)
-- and the executor (sell <id>, keep <id>, drop <id>, sacrifice <id>, built
-- only by invclean.actions.build) send through it, and it refuses anything
-- that is not one of those eight forms (invclean.actions.isAllowed).
-- `invclean plan` is still a dry run; only its links and the typed commands
-- clean/dispose/confirm/keep act, and each re-checks against a fresh invdata.
-- mark/unmark change only marks.lua and send nothing.
--
-- aard-inveq (0.5.0, optional): `invclean plan` and `invclean clean` first
-- call inveq.api.getCandidates (aard-inveq's docs/api.md) through pcall, and
-- start their own scan only after it answered or timed out. Those reads are
-- inveq's, sent by inveq; nothing of invclean's goes out while it waits.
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
local actions = require("invclean.actions")
local execute = require("invclean.execute")
local actionlog = require("invclean.actionlog")
local marksmod = require("invclean.marks")
local gear = require("invclean.gear")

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
  pending = nil,      -- a prepared clean/dispose/markall batch waiting for confirm
  linkIndex = {},     -- "<id>" -> snapshot of every item a printed link may name
  actionActive = false,
  refusedSends = {},
  gearWait = nil,     -- set while waiting for aard-inveq's answer
  gearInfo = nil,     -- aard-inveq's last answer when it was available
}

-- Optional settings file, outside the package folder so it survives upgrades:
--   <profile>/aard-invclean-data/config.lua   e.g.  return { keyWarnDays = 5 }
function invclean.dataDir()
  return getMudletHomeDir() .. "/aard-invclean-data"
end
function invclean.configPath() return invclean.dataDir() .. "/config.lua" end
function invclean.rulesPath() return invclean.dataDir() .. "/rules.lua" end
function invclean.cachePath() return invclean.dataDir() .. "/cache.lua" end
function invclean.logPath() return invclean.dataDir() .. "/actions.log" end
function invclean.unknownPath() return invclean.dataDir() .. "/unknown-replies.txt" end
function invclean.marksPath() return invclean.dataDir() .. "/marks.lua" end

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
-- The Lua code a link runs when clicked. Built only from fixed names and a
-- digits-only id; anything else gets no link (plain text).
local function linkCode(link)
  if type(link) ~= "table" then return nil end
  if link.batch == "clean" or link.batch == "dispose" or link.batch == "markall" then
    return string.format("if invclean then invclean.prepare(%q) end", link.batch)
  end
  if link.confirm then return "if invclean then invclean.confirm() end" end
  if link.cancel then return "if invclean then invclean.cancel() end" end
  if actions.ACTIONS[link.kind] and type(link.id) == "string" and string.find(link.id, "^%d+$") then
    return string.format("if invclean then invclean.click(%q, %q) end", link.kind, link.id)
  end
  return nil
end

local function printSegments(lines)
  for _, segs in ipairs(lines) do
    for _, sg in ipairs(segs) do
      if sg.color then fg(sg.color) end
      local code = sg.link and linkCode(sg.link)
      if code then
        echoLink(sg.text, code, sg.hint or "", true)
      else
        echo(sg.text)
      end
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

-- The action log (actions.log, unknown-replies.txt).
invclean.log = actionlog.new{ path = invclean.logPath(), unknownPath = invclean.unknownPath(),
  now = clock }
local function logAction(kind, text)
  makeDataDir()
  pcall(invclean.log.write, invclean.log, kind, text)
end

-- THE ONE send() of this package. Only the eight allowed forms pass.
local function gateSend(cmd)
  if not actions.isAllowed(cmd) then
    invclean.refusedSends[#invclean.refusedSends + 1] = cmd
    logAction("REFUSED", tostring(cmd))
    sayLater("refused to send '" .. tostring(cmd) .. "' (not an allowed command)")
    return false
  end
  if invclean.actionActive and not actions.isMutating(cmd) then logAction("SEND", cmd) end
  send(cmd, false)
  return true
end

invclean.executor = execute.new{
  send = gateSend,
  timer = function(seconds, fn) return tempTimer(seconds, fn) end,
  cancelTimer = function(id) killTimer(id) end,
  config = config,
  onLog = function(kind, text)
    logAction(kind, text)
    if invclean and invclean.debug and kind ~= "RECV" then sayLater("debug " .. kind .. ": " .. tostring(text)) end
  end,
  onUnknown = function(cmd, lines, why)
    makeDataDir()
    pcall(invclean.log.unknown, invclean.log, cmd, lines, why)
  end,
}

invclean.scanner = scan.new{
  send = gateSend,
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
  -- Decided before the scanner sees the line: an action started by a scan
  -- that ends on this very line must not take the line as its reply.
  local executorWaiting = invclean.executor:wantsLines()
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
  -- Action replies are watched, never hidden.
  if executorWaiting and invclean.executor:wantsLines() then invclean.executor:feed(current) end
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

-- The marks (marks.lua), loaded from disk on first use. A corrupt file is
-- ignored with one warning line.
local function getMarks()
  if invclean.marks then return invclean.marks end
  local ok, m, warn = pcall(marksmod.load, invclean.marksPath())
  if not ok then m, warn = marksmod.new(), "marks.lua unreadable: ignored, starting with no marks" end
  if warn then sayLater(warn) end
  invclean.marks = m
  return m
end

local function saveMarks()
  makeDataDir()
  local ok, err = getMarks():save(invclean.marksPath())
  if not ok then sayLater("could not save " .. invclean.marksPath() .. ": " .. tostring(err)) end
end

-- What classification and the action checks need, read now. The ids
-- aard-inveq named in its last available answer stay GEAR-CANDIDATE (an id
-- is one object, so an old answer can only protect, never expose).
local function ctxFor(rules)
  local c = getCache()
  return { rules = rules, marks = getMarks().entries,
    lookup = function(item) return c:get(item) end,
    candidates = invclean.gearInfo and invclean.gearInfo.byId or nil }
end

-- What `clean` takes besides SELL and REFUSED.
local function cleanOpts(info)
  return { cleanGear = config.cleanGear ~= false, cleanReview = config.cleanReview ~= false,
    level = charLevel(), cleanSkipCandidates = config.cleanSkipCandidates ~= false,
    gearLevelMargin = tonumber(config.gearLevelMargin) or 0, inveq = info }
end

-- aard-inveq's public API table (the `inveq` global), or nil. Never throws.
local function inveqApi()
  local ok, a = pcall(function()
    if type(inveq) ~= "table" then return nil end
    return inveq.api
  end)
  if ok then return a end
  return nil
end

-- Why no scan of ours may start now, or nil: we wait for aard-inveq, or
-- aard-inveq is reading the game's replies itself (replies would mix).
local function blocked()
  if invclean.gearWait then return "waiting for aard-inveq (invclean stop aborts)" end
  if gear.inveqBusy(inveqApi()) then
    return "aard-inveq is scanning (eqcheck, a lookup or a recording); try again when it is done"
  end
  return nil
end

-- Ask aard-inveq which gear is an upgrade, then fn(info, async). Strictly
-- one after the other: fn starts our scan only after the answer (or the
-- timeout). When aard-inveq is absent, wrong or fails: one line, info
-- unavailable, and fn behaves as 0.4.0.
local function withInveq(fn)
  local api = inveqApi()
  local token = {}
  local sync = true
  invclean.gearWait = token
  if api ~= nil then say("asking aard-inveq which gear is an upgrade (invclean sends nothing meanwhile)") end
  token.handle = gear.inveqCandidates({
    api = api,
    timeout = tonumber(config.inveqTimeoutSec) or 30,
    timer = function(seconds, f) return tempTimer(seconds, f) end,
    cancelTimer = function(id) killTimer(id) end,
  }, function(info)
    if not invclean or invclean.gearWait ~= token then return end
    invclean.gearWait = nil
    invclean.lastInveq = info
    invclean.gearInfo = info.available and info or nil
    if not info.available then
      local out = sync and say or sayLater
      out(gear.unavailableLine(info.reason))
    end
    fn(info, not sync)
  end)
  sync = false
end

-- Cancel a wait for aard-inveq (its late answer is ignored). True if one ran.
local function cancelInveqWait()
  local w = invclean.gearWait
  if not w then return false end
  invclean.gearWait = nil
  if w.handle then pcall(w.handle.cancel) end
  return true
end

-- The rules without creating files or printing (pending-batch checks).
local function quietRules()
  local ok, r = pcall(rulesmod.load, invclean.rulesPath())
  if ok and r then return r end
  return rulesmod.defaults()
end

-- After every fresh scan: forget marks of items no longer carried (or
-- dispose marks of items now kept), and bring the automatic marks (nosell,
-- value 0, disposeNames) in line with the cached details and the rules.
local function refreshMarks(result, rules)
  local m = getMarks()
  local changed = m:cleanup(result) > 0
  local auto = actions.autoMarks(result, ctxFor(rules or quietRules()))
  if m:syncAuto(auto, clock()) then changed = true end
  if changed then saveMarks() end
end

-- Remember the snapshot of every top-level item a printed link may name.
local function rememberLinks(model)
  for id, snap in pairs(model.index or {}) do invclean.linkIndex[id] = snap end
end

-- A fresh scan while a batch waits for confirm: drop the batch if any of
-- its items changed (gone, renamed, re-levelled, now kept, ...).
local function checkPendingAgainst(result)
  local p = invclean.pending
  if not p then return end
  local ok, reasons = actions.checkPending(p, result, ctxFor(quietRules()), clock())
  if not ok then
    invclean.pending = nil
    sayLater("the pending " .. p.kind .. " batch was cancelled, nothing was sent: "
      .. table.concat(reasons, "; "))
  end
end

-- Run the inventory scan, then fn(scanResult) unless stopped or failed.
-- opts.later: print the start text with sayLater (from triggers/timers);
-- opts.skipPending: do not check the pending batch (confirm does it itself);
-- opts.onFail(): runs when the scan stops, fails or cannot start.
local function scanThen(startText, fn, opts)
  opts = opts or {}
  if invclean.executor:isRunning() then
    local out = opts.later and sayLater or say
    out("actions are running (invclean stop aborts); nothing else is sent meanwhile")
    if opts.onFail then opts.onFail() end
    return
  end
  local why = blocked()
  if why then
    local out = opts.later and sayLater or say
    out(why .. "; nothing sent")
    if opts.onFail then opts.onFail() end
    return
  end
  local ok, why = invclean.scanner:scan(function(result)
    invclean.lastScan = result
    if result.status == "stopped" then
      sayLater("stopped")
      if opts.onFail then opts.onFail() end
      return
    end
    if result.status ~= "ok" then
      sayLater("scan " .. tostring(result.status) .. ": " .. table.concat(result.errors or {}, "; "))
      if opts.onFail then opts.onFail() end
      return
    end
    refreshMarks(result)
    if not opts.skipPending then checkPendingAgainst(result) end
    fn(result)
  end)
  local out = opts.later and sayLater or say
  if ok then out(startText) else
    out(why)
    if opts.onFail then opts.onFail() end
  end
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

-- Before asking aard-inveq: what would stop our scan anyway.
local function preflight()
  if invclean.executor:isRunning() then
    return "actions are running (invclean stop aborts); nothing else is sent meanwhile"
  end
  if invclean.scanner:isRunning() then return "a scan is already running" end
  return blocked()
end

function invclean.plan(all)
  local b = preflight()
  if b then return say(b) end
  local rules, msgs = loadRules()
  invclean.lastRules = rules
  for _, m in ipairs(msgs) do say(m) end
  withInveq(function(info, async)
    scanThen("planning (read-only): reading inventory, keyring, containers and invdetails",
      function(result)
        runDeep(result, rules, function(_, _, notes)
          refreshMarks(result, rules)
          local c = getCache()
          local co = cleanOpts(info)
          local model = plan.model(result, {
            rules = rules,
            lookup = function(item) return c:get(item) end,
            level = co.level,
            deepNotes = notes,
            marks = getMarks().entries,
            now = clock(),
            cleanGear = co.cleanGear,
            cleanReview = co.cleanReview,
            inveq = info,
            cleanSkipCandidates = co.cleanSkipCandidates,
            gearLevelMargin = co.gearLevelMargin,
          })
          invclean.lastPlan = model
          rememberLinks(model)
          local lines = plan.build(model, { all = all, links = true })
          invclean.lastReport = lines
          sayLater(lines)
        end)
      end, { later = async })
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

---------------------------------------------------------------------------
-- Actions (Session 3). Every path: fresh scan -> actions.revalidate ->
-- executor, which checks each step again right before sending it.

local function busy()
  if invclean.executor:isRunning() then return "actions are running (invclean stop aborts)" end
  if invclean.scanner:isRunning() then return "a scan is already running" end
  return blocked()
end

local function beginActions(label)
  invclean.actionActive = true
  logAction("FLOW", label)
end

local function endActions()
  if invclean then invclean.actionActive = false end
end

-- Plain lines as one block (no "[invclean]" on each line).
local function sayLines(lines)
  local block = {}
  for _, l in ipairs(lines) do block[#block + 1] = { { text = l } } end
  sayLater(block)
end

-- After a clean run: the REFUSED section of a fresh plan, with its links.
local function printRefused(result, rules)
  local c = getCache()
  local model = plan.model(result, { rules = rules, lookup = function(item) return c:get(item) end,
    marks = getMarks().entries, now = clock() })
  if (model.counts.REFUSED or 0) == 0 then return end
  rememberLinks(model)
  sayLater(plan.build(model, { links = true, only = { "REFUSED" } }))
  sayLater("Try them at another shop next time, or [mark for disposal] what nobody will buy.")
end

-- Run steps through the executor, then record the outcome in marks.lua,
-- summarise, and verify with a fresh scan.
local function runSteps(steps, scanResult, ctx, rules, after)
  local ok, why = invclean.executor:run(steps, function(kind, target)
    return actions.revalidate(kind, target, scanResult, ctx)
  end, function(result)
    local m = getMarks()
    for _, r in ipairs(result.records) do
      if r.item then
        if r.status == "refused" then
          m:markRefused(r.item, r.keeper, clock())
        elseif r.status == "sold" or r.status == "disposed" or r.status == "kept" then
          m:remove(r.item.id)
        end
      end
    end
    saveMarks()
    local lines = execute.summary(result)
    for _, l in ipairs(lines) do logAction("RESULT", l) end
    sayLines(lines)
    scanThen("checking the result with a fresh invdata", function(fresh)
      local problems = execute.verify(result, fresh)
      for _, l in ipairs(problems) do logAction("VERIFY", l) end
      if #problems == 0 then
        sayLater("verified: the inventory matches the result above")
      else
        sayLines(problems)
      end
      if after then after(fresh) end
      endActions()
    end, { later = true, onFail = endActions })
  end)
  if not ok then
    sayLater(why)
    endActions()
  end
end

-- mark / unmark: local only, after the same fresh check.
local function applyLocal(kind, row, verdict)
  local m = getMarks()
  if kind == "mark" then
    local reason = verdict.category == "REFUSED" and verdict.keeper and ("refused by " .. verdict.keeper) or "user"
    m:markDispose(row, reason, clock())
  else
    -- back to what it was: a remembered refusal stays
    local e = m:get(row.id)
    m:remove(row.id)
    if e and e.keeper then m:markRefused(row, e.keeper, e.time) end
  end
  saveMarks()
  logAction("MARK", kind .. " " .. actions.idString(row.id) .. " " .. row.name)
end

-- One item, one action: a link click or a typed keep/mark/unmark <id>.
local function runSingle(kind, target)
  local b = busy()
  if b then return say(b .. "; nothing sent") end
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  beginActions(kind .. " " .. tostring(actions.idString(target.id)))
  scanThen("checking the item against a fresh invdata before '" .. kind .. "'", function(result)
    local ctx = ctxFor(rules)
    local ok, why = actions.revalidate(kind, target, result, ctx)
    if not ok then
      logAction("SKIP", kind .. " " .. tostring(actions.idString(target.id)) .. ": " .. why)
      sayLater("not done: " .. tostring(target.name or actions.idString(target.id)) .. ": " .. why)
      return endActions()
    end
    if actions.LOCAL[kind] then
      applyLocal(kind, ok.item, ok.verdict)
      sayLater(string.format("%s: %s (id %s). Nothing was sent to the game.",
        kind == "mark" and "marked for disposal" or "unmarked", ok.item.name, actions.idString(ok.item.id)))
      return endActions()
    end
    runSteps({ { kind = kind, target = actions.snapshot(ok.item) } }, result, ctx, rules)
  end, { onFail = endActions })
end

-- A per-item link. The id must be one a printed link named; a stale or
-- crafted call still goes through the fresh checks.
function invclean.click(kind, idstr)
  if not actions.ACTIONS[kind] or type(idstr) ~= "string" or not actions.idString(idstr) then
    return say("refused: not a valid link; nothing sent")
  end
  local snap = invclean.linkIndex[idstr]
  if not snap then
    return say("id " .. idstr .. " is not in the last plan; run invclean plan again. Nothing sent.")
  end
  runSingle(kind, snap)
end

-- Typed `invclean keep|mark|unmark <id>`: digits only.
function invclean.byId(kind, arg)
  if type(arg) ~= "string" or not string.find(arg, "^%d+$") or not actions.idString(arg) then
    return say("usage: invclean " .. kind .. " <object id>  (digits only, e.g. invclean " .. kind .. " 4001833296)")
  end
  runSingle(kind, { id = arg })
end
function invclean.keepId(arg) return invclean.byId("keep", arg) end

-- `invclean clean` / `invclean dispose` and the top/header links: show the list.
function invclean.prepare(batch)
  if not actions.BATCHES[batch] then return say("unknown batch") end
  local b = busy()
  if b then return say(b) end
  invclean.pending = nil
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  local function go(info, async)
    scanThen("reading the inventory for " .. batch .. " (read-only)", function(result)
      runDeep(result, rules, function(_, _, notes)
        for _, n in ipairs(notes) do sayLater("note: " .. n) end
        refreshMarks(result, rules)
        local p, why = actions.prepare(batch, result, ctxFor(rules), clock(), cleanOpts(info))
        if not p then return sayLater(why .. ". Nothing sent.") end
        invclean.pending = p
        sayLater(actions.confirmLines(p))
      end)
    end, { skipPending = true, later = async })
  end
  -- Only clean sells gear: it asks aard-inveq first.
  if batch == "clean" then withInveq(go) else go(nil, false) end
end

function invclean.cancel()
  if not invclean.pending then return say("nothing to cancel") end
  local kind = invclean.pending.kind
  invclean.pending = nil
  say(kind .. " cancelled; nothing was sent")
end

function invclean.confirm()
  local p = invclean.pending
  if not p then return say("nothing to confirm") end
  local b = busy()
  if b then return say(b) end
  invclean.pending = nil   -- one confirm per batch
  local ok, reasons = actions.checkPending(p, nil, nil, clock())
  if not ok then
    return say("the " .. p.kind .. " list " .. table.concat(reasons, "; ")
      .. "; nothing sent. Run invclean " .. p.kind .. " again.")
  end
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  beginActions("batch " .. p.kind .. " (" .. #p.targets .. ")")
  scanThen(string.format("checking the %d item%s against a fresh invdata", #p.targets,
    #p.targets == 1 and "" or "s"), function(result)
    -- The batch's own inveq list and exclusions: nothing excluded sneaks in.
    local ctx = actions.pendingCtx(p, ctxFor(rules))
    local good, why = actions.checkPending(p, result, ctx, clock())
    if not good then
      for _, r in ipairs(why) do logAction("INVALID", r) end
      sayLater("the " .. p.kind .. " list is no longer valid, nothing was sent:")
      sayLines(why)
      sayLater("run invclean " .. (p.kind == "markall" and "plan" or p.kind) .. " again to see the current list")
      return endActions()
    end
    if p.kind == "markall" then
      for _, t in ipairs(p.targets) do
        local r = actions.revalidate("mark", t, result, ctx)
        applyLocal("mark", r.item, r.verdict)
      end
      sayLater(string.format("marked %d item%s for disposal. Nothing was sent to the game; "
        .. "invclean dispose disposes of them.", #p.targets, #p.targets == 1 and "" or "s"))
      return endActions()
    end
    local steps = {}
    for _, t in ipairs(p.targets) do steps[#steps + 1] = { kind = p.action, target = t } end
    sayLater(string.format("sending %d %s action%s, %d ms apart (invclean stop aborts)",
      #steps, p.action, #steps == 1 and "" or "s", tonumber(config.actionDelayMs) or 300))
    runSteps(steps, result, ctx, rules, p.kind == "clean" and function(fresh)
      printRefused(fresh, rules)
    end or nil)
  end, { skipPending = true, onFail = endActions })
end

function invclean.showLog()
  say("action log: " .. invclean.logPath())
  local lines = actionlog.tail(invclean.logPath(), 20)
  if not lines or #lines == 0 then return say("(empty)") end
  for _, l in ipairs(lines) do echo(l .. "\n") end
end

function invclean.marksInfo(rest)
  local m = getMarks()
  if rest == "clear" then
    return say(string.format("this deletes all %d marks (disposal marks and remembered refusals). "
      .. "Type: invclean marks clear confirm", m:count()))
  end
  if rest == "clear confirm" then
    m:clear()
    os.remove(invclean.marksPath())
    return say("marks cleared: " .. invclean.marksPath())
  end
  local s = m:summary()
  say(string.format("marks: %d (%s)", s.total, invclean.marksPath()))
  local reasons = {}
  for r in pairs(s.dispose) do reasons[#reasons + 1] = r end
  table.sort(reasons)
  for _, r in ipairs(reasons) do say(string.format("  marked for disposal, %s: %d", r, s.dispose[r])) end
  say(string.format("  refused by a shop (not marked): %d", s.refused))
end

function invclean.start()
  if invclean.executor:isRunning() then
    return say("actions are running (invclean stop aborts); nothing else is sent meanwhile")
  end
  local why = blocked()
  if why then return say(why .. "; nothing sent") end
  local ok, why = invclean.scanner:scan(function(result)
    invclean.lastScan = result
    if result.status == "stopped" then
      sayLater("stopped")
      return
    end
    refreshMarks(result)
    checkPendingAgainst(result)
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
  elseif verb == "sell" then
    say("use invclean clean (it lists what would be sold and asks for confirmation)")
  elseif verb == "clean" or verb == "dispose" then
    if rest ~= "" then
      say("usage: invclean " .. verb .. "  (no arguments: it lists the items and asks for confirmation)")
    else
      invclean.prepare(verb)
    end
  elseif verb == "confirm" then
    invclean.confirm()
  elseif verb == "cancel" then
    invclean.cancel()
  elseif verb == "keep" or verb == "mark" or verb == "unmark" then
    invclean.byId(verb, rest)
  elseif verb == "marks" then
    invclean.marksInfo(string.lower(rest))
  elseif verb == "log" then
    invclean.showLog()
  elseif verb == "stop" then
    local any = false
    if invclean.pending then
      invclean.pending = nil
      any = true
      say("pending batch cancelled")
    end
    if cancelInveqWait() then
      any = true
      say("stopped waiting for aard-inveq (its own scan finishes by itself; inveq stop stops it)")
    end
    if invclean.scanner:stop() then any = true end
    if invclean.executor:stop() then any = true end
    if not any then say("nothing to stop") end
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
  pcall(function() if self.gearWait and self.gearWait.handle then self.gearWait.handle.cancel() end end)
  self.gearWait = nil
  pcall(function() self.executor:shutdown() end)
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
