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
-- sell/dispose/confirm/keep act, and each re-checks against a fresh invdata.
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
local refusedmod = require("invclean.refused")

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
  pending = nil,      -- a prepared sell/dispose batch waiting for confirm
  actionActive = false,
  refusedSends = {},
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
function invclean.refusedPath() return invclean.dataDir() .. "/refused.lua" end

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
  if link.batch == "sell" or link.batch == "dispose" then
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

-- The shop-refused list, loaded from disk on first use.
local function getRefused()
  if invclean.refusedList then return invclean.refusedList end
  local ok, r, warn = pcall(refusedmod.load, invclean.refusedPath())
  if not ok then r, warn = refusedmod.new(), "refused.lua unreadable, starting empty" end
  if warn then sayLater(warn) end
  invclean.refusedList = r
  return r
end

-- What classification and the action checks need, read now.
local function ctxFor(rules)
  local c = getCache()
  return { rules = rules, refused = getRefused():set(),
    lookup = function(item) return c:get(item) end }
end

-- The rules without creating files or printing (pending-batch checks).
local function quietRules()
  local ok, r = pcall(rulesmod.load, invclean.rulesPath())
  if ok and r then return r end
  return rulesmod.defaults()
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
          refused = getRefused():set(),
        })
        invclean.lastPlan = model
        local lines = plan.build(model, { all = all, links = true })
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

---------------------------------------------------------------------------
-- Actions (Session 3). Every path: fresh scan -> actions.revalidate ->
-- executor, which checks each step again right before sending it.

local function busy()
  if invclean.executor:isRunning() then return "actions are running (invclean stop aborts)" end
  if invclean.scanner:isRunning() then return "a scan is already running" end
  return nil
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

-- Run steps through the executor, then summarise and verify with a fresh scan.
local function runSteps(steps, scanResult, ctx)
  local ok, why = invclean.executor:run(steps, function(kind, target)
    return actions.revalidate(kind, target, scanResult, ctx)
  end, function(result)
    local lines = execute.summary(result)
    local refusedNow = 0
    for _, r in ipairs(result.records) do
      if r.status == "refused" and r.item then
        getRefused():add(r.item, r.keeper, clock())
        refusedNow = refusedNow + 1
      end
    end
    if refusedNow > 0 then
      makeDataDir()
      local saved, err = getRefused():save(invclean.refusedPath())
      if not saved then sayLater("could not save " .. invclean.refusedPath() .. ": " .. tostring(err)) end
    end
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
      endActions()
    end, { later = true, onFail = endActions })
  end)
  if not ok then
    sayLater(why)
    endActions()
  end
end

-- One item, one action: a [keep]/[sell]/[dispose] click or `invclean keep <id>`.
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
      sayLater("not sent: " .. tostring(target.name or actions.idString(target.id)) .. ": " .. why)
      return endActions()
    end
    local snap = actions.snapshot(ok.item)
    runSteps({ { kind = kind, target = snap } }, result, ctx)
  end, { onFail = endActions })
end

-- A per-item link. The id must be in the last plan's snapshot; a stale or
-- crafted call still goes through the fresh checks.
function invclean.click(kind, idstr)
  if not actions.ACTIONS[kind] or type(idstr) ~= "string" or not actions.idString(idstr) then
    return say("refused: not a valid link; nothing sent")
  end
  local snap = invclean.lastPlan and invclean.lastPlan.index and invclean.lastPlan.index[idstr]
  if not snap then
    return say("id " .. idstr .. " is not in the last plan; run invclean plan again. Nothing sent.")
  end
  runSingle(kind, snap)
end

-- `invclean keep <id>`: digits only.
function invclean.keepId(arg)
  if type(arg) ~= "string" or not string.find(arg, "^%d+$") or not actions.idString(arg) then
    return say("usage: invclean keep <object id>  (digits only, e.g. invclean keep 4001833296)")
  end
  runSingle("keep", { id = arg })
end

-- `invclean sell` / `invclean dispose` and the header links: show the batch.
function invclean.prepare(kind)
  if not actions.BATCH_CATEGORY[kind] then return say("unknown batch") end
  local b = busy()
  if b then return say(b) end
  invclean.pending = nil
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  scanThen("reading the inventory for the " .. kind .. " batch (read-only)", function(result)
    runDeep(result, rules, function(_, _, notes)
      for _, n in ipairs(notes) do sayLater("note: " .. n) end
      local p, why = actions.prepare(kind, result, ctxFor(rules), clock())
      if not p then return sayLater(why .. ". Nothing sent.") end
      invclean.pending = p
      sayLater(actions.confirmLines(p))
    end)
  end, { skipPending = true })
end

function invclean.cancel()
  if not invclean.pending then return say("nothing to cancel") end
  local kind = invclean.pending.kind
  invclean.pending = nil
  say(kind .. " batch cancelled; nothing was sent")
end

function invclean.confirm()
  local p = invclean.pending
  if not p then return say("nothing to confirm") end
  local b = busy()
  if b then return say(b) end
  invclean.pending = nil   -- one confirm per batch
  local ok, reasons = actions.checkPending(p, nil, nil, clock())
  if not ok then
    return say("the " .. p.kind .. " batch " .. table.concat(reasons, "; ")
      .. "; nothing sent. Run invclean " .. p.kind .. " again.")
  end
  local rules, msgs = loadRules()
  for _, m in ipairs(msgs) do say(m) end
  beginActions("batch " .. p.kind .. " (" .. #p.targets .. ")")
  scanThen(string.format("checking the %d item%s against a fresh invdata", #p.targets,
    #p.targets == 1 and "" or "s"), function(result)
    local ctx = ctxFor(rules)
    local good, why = actions.checkPending(p, result, ctx, clock())
    if not good then
      for _, r in ipairs(why) do logAction("INVALID", r) end
      sayLater("the " .. p.kind .. " batch is no longer valid, nothing was sent:")
      sayLines(why)
      sayLater("run invclean " .. p.kind .. " again to see the current list")
      return endActions()
    end
    local steps = {}
    for _, t in ipairs(p.targets) do steps[#steps + 1] = { kind = p.kind, target = t } end
    sayLater(string.format("sending %d %s action%s, %d ms apart (invclean stop aborts)",
      #steps, p.kind, #steps == 1 and "" or "s", tonumber(config.actionDelayMs) or 300))
    runSteps(steps, result, ctx)
  end, { skipPending = true, onFail = endActions })
end

function invclean.showLog()
  say("action log: " .. invclean.logPath())
  local lines = actionlog.tail(invclean.logPath(), 20)
  if not lines or #lines == 0 then return say("(empty)") end
  for _, l in ipairs(lines) do echo(l .. "\n") end
end

function invclean.refusedInfo(rest)
  local r = getRefused()
  if rest == "clear" then
    r:clear()
    os.remove(invclean.refusedPath())
    return say("shop-refused list cleared")
  end
  say(string.format("shop-refused list: %d item%s, %s", r:count(), r:count() == 1 and "" or "s",
    invclean.refusedPath()))
end

function invclean.start()
  if invclean.executor:isRunning() then
    return say("actions are running (invclean stop aborts); nothing else is sent meanwhile")
  end
  local ok, why = invclean.scanner:scan(function(result)
    invclean.lastScan = result
    if result.status == "stopped" then
      sayLater("stopped")
      return
    end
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
  elseif verb == "sell" or verb == "dispose" then
    if rest ~= "" then
      say("usage: invclean " .. verb .. "  (no arguments: it lists the items and asks for confirmation)")
    else
      invclean.prepare(verb)
    end
  elseif verb == "confirm" then
    invclean.confirm()
  elseif verb == "cancel" then
    invclean.cancel()
  elseif verb == "keep" then
    invclean.keepId(rest)
  elseif verb == "log" then
    invclean.showLog()
  elseif verb == "refused" then
    invclean.refusedInfo(string.lower(rest))
  elseif verb == "stop" then
    local any = false
    if invclean.pending then
      invclean.pending = nil
      any = true
      say("pending batch cancelled")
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
