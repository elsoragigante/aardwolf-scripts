-- A small stand-in for the Mudlet Lua API, enough to run the generated
-- package script outside Mudlet. Lua 5.1. Only the functions the glue uses.
--
--   local fm = fakemudlet.new{ home = "/tmp/x", responses = {...} }
--   fm:load(scriptSource)        -- run the package script (an install)
--   fm:input("invclean")       -- the user types a command
--   fm:run()                     -- fire timers in time order
--   fm:uninstall("aard-invclean")   -- raise sysUninstallPackage
local util = require("invclean.util")

local M = {}

function M.new(opts)
  opts = opts or {}
  local fm = {
    now = 0, seq = 0,
    triggers = {}, aliases = {}, timers = {}, handlers = {}, anon = {},
    sent = {}, echoed = {}, screen = {}, deleted = 0, links = {}, colors = {},
    responses = opts.responses or {},
    latency = opts.latency or 0.1,
  }
  local env = setmetatable({}, { __index = _G })
  fm.env = env

  -- A private package/require so the script's preloads stay in this env.
  env.package = { loaded = {}, preload = {}, path = "", cpath = "" }
  env.require = function(name)
    local loaded = env.package.loaded[name]
    if loaded ~= nil then return loaded end
    local loader = env.package.preload[name]
    if not loader then error("module '" .. name .. "' not found (fake require)") end
    local value = loader(name)
    if value == nil then value = true end
    env.package.loaded[name] = value
    return value
  end

  local function nextId()
    fm.seq = fm.seq + 1
    return fm.seq
  end
  local function compile(code)
    if type(code) == "function" then return code end
    local f = assert(loadstring(code))
    setfenv(f, env)
    return f
  end
  local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
  end
  fm.count = count

  env.tempRegexTrigger = function(regex, code)
    local id = nextId()
    fm.triggers[id] = { regex = regex, fn = compile(code) }
    return id
  end
  env.killTrigger = function(id)
    local had = fm.triggers[id] ~= nil
    fm.triggers[id] = nil
    return had
  end
  env.tempAlias = function(regex, code)
    local id = nextId()
    fm.aliases[id] = { regex = regex, fn = compile(code) }
    return id
  end
  env.killAlias = function(id) fm.aliases[id] = nil end
  env.tempTimer = function(seconds, code, repeating)
    local id = nextId()
    fm.timers[id] = { at = fm.now + seconds, every = repeating and seconds or nil,
      fn = compile(code), seq = id }
    return id
  end
  env.killTimer = function(id)
    local had = fm.timers[id] ~= nil
    fm.timers[id] = nil
    return had
  end
  env.registerNamedEventHandler = function(user, name, event, fn)
    fm.handlers[user .. "/" .. name] = { event = event, fn = fn }
    return true
  end
  env.deleteNamedEventHandler = function(user, name)
    local had = fm.handlers[user .. "/" .. name] ~= nil
    fm.handlers[user .. "/" .. name] = nil
    return had
  end
  env.getEpoch = function() return fm.now end
  env.getMudletHomeDir = function() return opts.home or "." end
  env.lfs = { mkdir = function(path) os.execute('mkdir -p "' .. path .. '"') return true end }
  -- Like Mudlet, echo() appends to the line being processed; if a trigger
  -- then deletes that line, the echoed text is gone with it.
  env.echo = function(text)
    if fm.lineEcho then
      fm.lineEcho[#fm.lineEcho + 1] = text
    else
      fm.echoed[#fm.echoed + 1] = text
    end
  end
  env.fg = function(color) fm.colors[#fm.colors + 1] = color end
  env.resetFormat = function() end
  -- echoLink(text, command, hint, useCurrentFormat): the link text is shown;
  -- the command runs only through fm:click(i).
  env.echoLink = function(text, command, hint, useCurrent)
    fm.links[#fm.links + 1] = { text = text, command = command, hint = hint, useCurrent = useCurrent }
    env.echo(text)
    return true
  end
  -- Partial edits of the current line, as in Mudlet's UI functions:
  -- selectString(text, n) is a plain substring match and returns the
  -- 0-based position or -1; replace(with) replaces the selection.
  env.selectString = function(text, n)
    fm.selection = nil
    local from = 1
    for _ = 1, n or 1 do
      local s0, e0 = string.find(fm.current or "", text, from, true)
      if not s0 then return -1 end
      fm.selection = { s0, e0 }
      from = e0 + 1
    end
    return fm.selection[1] - 1
  end
  env.replace = function(with)
    local sel = fm.selection
    if not sel then return nil, "nothing selected" end
    fm.current = string.sub(fm.current, 1, sel[1] - 1) .. with .. string.sub(fm.current, sel[2] + 1)
    fm.selection = nil
    fm.edits = (fm.edits or 0) + 1
    return true
  end
  env.deselect = function() fm.selection = nil end
  env.deleteLine = function()
    fm.deleted = fm.deleted + 1
    fm.currentDeleted = true
  end
  env.send = function(cmd)
    fm.sent[#fm.sent + 1] = cmd
    local resp = fm.responses[cmd]
    if type(resp) == "function" then resp = resp(cmd) end
    if resp then
      local id = nextId()
      fm.timers[id] = { at = fm.now + fm.latency, seq = id, net = true, fn = function()
        for _, l in ipairs(util.toLines(resp)) do fm:line(l) end
      end }
    end
  end

  -- One line from the game: run every trigger (Mudlet sets `line`).
  function fm:line(text)
    env.line = text
    self.current = text
    self.currentDeleted = false
    self.lineEcho = {}
    local ids = {}
    for id in pairs(self.triggers) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local t = self.triggers[id]
      if t and t.regex == "^" then t.fn() end
    end
    local echoes = self.lineEcho
    self.lineEcho = nil
    for _, e in ipairs(echoes) do
      if self.currentDeleted then
        self.lostEcho = (self.lostEcho or 0) + 1
      else
        self.echoed[#self.echoed + 1] = e
      end
    end
    self.screen[#self.screen + 1] = { line = text, shown = self.current,
      deleted = self.currentDeleted }
  end

  -- The user types a command: run matching aliases. The package's alias
  -- regexes are "^word(?:\s+(.*))?$"; matches[2] is nil without arguments,
  -- as in Mudlet when the optional group does not take part.
  function fm:input(text)
    for _, a in pairs(self.aliases) do
      local word = string.match(a.regex, "^%^(%a+)%(%?:\\s%+%(%.%*%)%)%?%$$")
      if word then
        local rest = string.match(text, "^" .. word .. "%s+(.-)$")
        if text == word or rest then
          env.matches = { text, rest }
          a.fn()
          return true
        end
      end
    end
    return false
  end

  -- The user clicks link i: run its command as Mudlet would.
  function fm:click(i)
    local l = self.links[i]
    if type(l.command) == "function" then return l.command() end
    compile(l.command)()
  end

  -- Timers the script created (not the fake game's reply deliveries).
  function fm:scriptTimers()
    local n = 0
    for _, t in pairs(self.timers) do
      if not t.net then n = n + 1 end
    end
    return n
  end

  function fm:run(until_)
    while true do
      local best, bid
      for id, t in pairs(self.timers) do
        if not best or t.at < best.at or (t.at == best.at and t.seq < best.seq) then
          best, bid = t, id
        end
      end
      if not best or (until_ and best.at > until_) then
        if until_ and self.now < until_ then self.now = until_ end
        return
      end
      if best.at > self.now then self.now = best.at end
      if best.every then best.at = best.at + best.every else self.timers[bid] = nil end
      best.fn()
    end
  end

  function fm:load(source)
    local f = assert(loadstring(source, "=aard-invclean"))
    setfenv(f, env)
    f()
  end

  -- Raise a Mudlet event: run every handler registered for it.
  function fm:raise(event, ...)
    for _, h in pairs(self.handlers) do
      if h.event == event then h.fn(event, ...) end
    end
  end

  -- A GMCP char.status message: update the gmcp table, then raise the
  -- events Mudlet raises (gmcp.char, then gmcp.char.status).
  function fm:gmcpStatus(level)
    env.gmcp = env.gmcp or {}
    env.gmcp.char = env.gmcp.char or {}
    env.gmcp.char.status = { level = level }
    self:raise("gmcp.char", "char.status")
    self:raise("gmcp.char.status", "char.status")
  end

  function fm:uninstall(name)
    for _, h in pairs(self.handlers) do
      if h.event == "sysUninstallPackage" then h.fn("sysUninstallPackage", name) end
    end
  end

  return fm
end

return M
