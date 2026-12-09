-- Session C: coexistence with the OLD aard-invclean (either load order), the
-- `inveq` shim (only for it), and the one-time import of
-- <profile>/aard-invclean-data/ (config.lua, rules.lua, marks.lua, cache.lua).
local T = require("testlib")
local IG = require("icglue")
local G = require("ic_game")
local marksmod = require("aard.ic_marks")
local cachemod = require("aard.ic_cache")

local LINE = "[aard] aard-invclean is installed: uninstall it to use the built-in invclean; the old one keeps working"

local function occurrences(text, s)
  local n, from = 0, 1
  while true do
    local a, b = string.find(text, s, from, true)
    if not a then return n end
    n, from = n + 1, b + 1
  end
end

-- The old package's global, as aard-invclean 0.5.0 builds it (no _package).
local function oldInvclean()
  return { version = "0.5.0", config = {}, teardown = function() end }
end

local function aliasWords(fm)
  local out = {}
  for _, a in pairs(fm.aliases) do out[#out + 1] = string.match(a.regex, "^%^(%a+)") end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- Coexistence

T.test("old aard-invclean installed first: our invclean does not load, one line, the shim is there", function(c)
  local old = oldInvclean()
  local fm = IG.fresh("co-first", { globals = { invclean = old }, eq = "builtin" })
  c.eq(occurrences(IG.out(fm), LINE), 1, IG.out(fm))
  c.eq(fm.env.aard.ic, nil, "no invclean module")
  c.eq(fm.env.invclean, old, "the old global is untouched")
  c.eq(aliasWords(fm), { "aard", "eqcheck", "inveq" }, "the old invclean alias answers")
  c.eq(fm:input("invclean plan"), false, "no invclean alias of ours")
  c.eq(fm.env.inveq._package, "aard-scripts", "the shim for the old invclean")
  c.eq(fm.env.inveq.api.version, 1)
  c.eq(fm.sent, {}, "invmon stays off for the old executor")
  c.eq(fm.env.aard.engine:status().invmonSkipped, "the old aard-invclean is installed")
  fm:line(IG.PROMPT)
  fm:run()
  c.eq(occurrences(IG.out(fm), LINE), 1, "still one line")
  -- our uninstall leaves the old global alone, and removes our shim
  fm:uninstall("aard-scripts")
  c.eq(fm.env.invclean, old)
  c.eq(rawget(fm.env, "inveq"), nil)
end)

T.test("old aard-invclean loaded after us: switched off at the first tick, one line, shim published", function(c)
  local fm = IG.fresh("co-after", { settle = false, eq = "builtin" })
  c.truthy(fm.env.aard.ic ~= nil, "loaded first")
  c.eq(rawget(fm.env, "inveq"), nil, "no shim without the old package")
  -- the old package's script runs after ours (later in the script tree)
  fm.env.invclean = oldInvclean()
  fm:run()
  c.eq(fm.env.aard.ic, nil, "switched off")
  c.eq(occurrences(IG.out(fm), LINE), 1)
  c.eq(aliasWords(fm), { "aard", "eqcheck", "inveq" })
  c.eq(fm.env.inveq._package, "aard-scripts", "the shim now")
  -- the first prompt: invmon is not turned on (the old executor stops on tags)
  fm:line(IG.PROMPT)
  fm:run()
  c.eq(fm.sent, {})
  c.eq(occurrences(IG.out(fm), LINE), 1)
end)

T.test("aard-invclean uninstalled: the shim goes away at the next sync", function(c)
  local fm = IG.fresh("co-gone", { globals = { invclean = oldInvclean() }, eq = "builtin" })
  c.eq(fm.env.inveq._package, "aard-scripts")
  fm.env.invclean = nil   -- its teardown ran (uninstall)
  fm:line(IG.PROMPT)
  c.eq(rawget(fm.env, "inveq"), nil, "no shim without its client")
end)

T.test("old aard-invclean absent: our invclean loads, no shim, no line", function(c)
  local fm = IG.fresh("co-none", { eq = "builtin" })
  c.truthy(fm.env.aard.ic ~= nil)
  c.eq(occurrences(IG.out(fm), LINE), 0)
  c.eq(rawget(fm.env, "inveq"), nil)
  c.eq(aliasWords(fm), { "aard", "eqcheck", "invclean", "inveq" })
  c.eq(rawget(fm.env, "invclean"), nil, "we never define that global")
end)

T.test("old aard-inveq installed: eqcheck is off, invclean plans without the gear check (one line why)", function(c)
  local oldInveq = { api = { version = 1, isBusy = function() return false end,
    getCandidates = function() error("must not be called: invclean asks the built-in eqcheck only") end } }
  local fm = G.fresh("co-inveq", { globals = { inveq = oldInveq } })
  fm:input("invclean plan")
  fm:run()
  c.truthy(G.has(fm, "aard-inveq not available (the built-in eqcheck is off (the old aard-inveq is installed)): "
    .. "gear was not checked for upgrades"), G.out(fm))
  c.truthy(G.has(fm, "invclean plan (read-only)"))
end)

---------------------------------------------------------------------------
-- Import

local function write(path, text)
  os.execute('mkdir -p "' .. string.match(path, "^(.*)/") .. '"')
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

local function oldData(dir)
  write(dir .. "/config.lua", "return { actionDelayMs = 500, cleanGear = false, colour = 'red' }\n")
  write(dir .. "/rules.lua", 'return { sellTypes = { 10 }, protectNames = { "fishing permit" } }\n')
  local m = marksmod.new()
  m:markDispose({ id = 4100000029, name = "a silver ring", level = 12, type = 6 }, "user", 1765000000)
  m:markRefused({ id = 4100000011, name = "a bright red ball", level = 3, type = 10 }, "Xena", 1765000000)
  assert(m:save(dir .. "/marks.lua"))
  local cc = cachemod.new()
  cc:put({ id = 4100000011, name = "a bright red ball", level = 3, type = 10 },
    { id = 4100000011, value = 3, flags = { "v3" } }, 1765000000)
  assert(cc:save(dir .. "/cache.lua", 1765000000))
end

local function snapshot(dir)
  local s = {}
  for _, f in ipairs({ "config.lua", "rules.lua", "marks.lua", "cache.lua" }) do s[f] = IG.readFile(dir .. "/" .. f) end
  return s
end

T.test("import: once, one line, the user's config wins, the old files untouched, idempotent", function(c)
  local home = T.root .. "/build/test-ic-import"
  os.execute('rm -rf "' .. home .. '"')
  local old = home .. "/aard-invclean-data"
  oldData(old)
  local before = snapshot(old)
  local fm = IG.fresh("import", { home = home, keepHome = true, settle = false,
    config = "return { cleanGear = true }\n" })
  fm:run()
  local text = IG.out(fm)
  c.eq(occurrences(text, "imported from aard-invclean-data:"), 1, text)
  c.truthy(string.find(text, "[aard] imported from aard-invclean-data: settings (actionDelayMs), rules.lua, "
    .. "marks.lua (2 marks), cache.lua (1 item) (the old files are unchanged)", 1, true), text)
  c.eq(fm.env.aard.config.actionDelayMs, 500, "adopted")
  c.eq(fm.env.aard.config.cleanGear, true, "the new config.lua wins")
  local new = home .. "/aard-scripts-data"
  for _, f in ipairs({ "rules.lua", "marks.lua", "cache.lua" }) do
    c.eq(IG.readFile(new .. "/" .. f), before[f], f .. " copied byte for byte")
  end
  c.eq(snapshot(old), before, "the old files are unchanged")
  c.truthy(IG.readFile(new .. "/invclean-import.lua"), "the marker")
  -- the imported marks and cache are used
  c.eq(fm.env.aard.ic:getMarks():count(), 2)
  c.eq(fm.env.aard.ic:getCache():count(), 1)
  -- a reload: nothing imported again, the settings still adopted
  local fm2 = IG.fresh("import", { home = home, keepHome = true, settle = false })
  fm2:run()
  c.eq(occurrences(IG.out(fm2), "imported from"), 0, "once")
  c.eq(fm2.env.aard.config.actionDelayMs, 500, "from the marker")
  c.eq(snapshot(old), before)
  -- the old files changing later does not matter
  write(old .. "/config.lua", "return { actionDelayMs = 900 }\n")
  local fm3 = IG.fresh("import", { home = home, keepHome = true, settle = false })
  fm3:run()
  c.eq(fm3.env.aard.config.actionDelayMs, 500)
end)

T.test("import: bad or corrupt old files give one warning each and are skipped", function(c)
  local home = T.root .. "/build/test-ic-import-bad"
  os.execute('rm -rf "' .. home .. '"')
  local old = home .. "/aard-invclean-data"
  write(old .. "/config.lua", "return { deepMax = 'lots', keyWarnDays = 7 }\n")
  write(old .. "/rules.lua", "return { sellTypes = ")
  write(old .. "/marks.lua", "garbage here")
  write(old .. "/cache.lua", "return { version = 2, entries = {} }\n")
  local before = snapshot(old)
  local fm = IG.fresh("import-bad", { home = home, keepHome = true, settle = false, rules = false })
  fm:run()
  local text = IG.out(fm)
  c.eq(occurrences(text, "aard-invclean-data/rules.lua not imported (it did not load:"), 1, text)
  c.eq(occurrences(text, "aard-invclean-data/marks.lua not imported (it did not load:"), 1, text)
  c.eq(occurrences(text, "aard-invclean-data/cache.lua not imported (it did not load:"), 1, text)
  c.eq(occurrences(text, "aard-invclean setting 'deepMax' must be a number"), 1, text)
  c.truthy(string.find(text, "imported from aard-invclean-data: settings (keyWarnDays) (the old files are unchanged)", 1, true), text)
  c.eq(fm.env.aard.config.keyWarnDays, 7)
  c.eq(fm.env.aard.config.deepMax, 80)
  local new = home .. "/aard-scripts-data"
  c.eq(IG.readFile(new .. "/marks.lua"), nil, "not copied")
  c.eq(snapshot(old), before, "the old files are unchanged")
  -- a broken old config: one warning, the files still come over
  local home2 = T.root .. "/build/test-ic-import-bad2"
  os.execute('rm -rf "' .. home2 .. '"')
  oldData(home2 .. "/aard-invclean-data")
  write(home2 .. "/aard-invclean-data/config.lua", "return {")
  local fmb = IG.fresh("import-bad2", { home = home2, keepHome = true, settle = false })
  fmb:run()
  local tb = IG.out(fmb)
  c.eq(occurrences(tb, "aard-invclean's config.lua did not load"), 1, tb)
  c.truthy(string.find(tb, "imported from aard-invclean-data: rules.lua, marks.lua (2 marks), cache.lua (1 item)", 1, true), tb)
  -- an aard-scripts-data file of the same name is kept
  local home3 = T.root .. "/build/test-ic-import-keep"
  os.execute('rm -rf "' .. home3 .. '"')
  oldData(home3 .. "/aard-invclean-data")
  local fmc = IG.fresh("import-keep", { home = home3, keepHome = true, settle = false,
    files = { ["aard-scripts-data/rules.lua"] = "return { sellTypes = {} }\n" } })
  fmc:run()
  c.truthy(string.find(IG.out(fmc), "; kept the ones already in aard-scripts-data: rules.lua", 1, true), IG.out(fmc))
  c.eq(IG.readFile(home3 .. "/aard-scripts-data/rules.lua"), "return { sellTypes = {} }\n")
end)

T.test("import: not while the old aard-invclean is installed; nothing to import, no line", function(c)
  local home = T.root .. "/build/test-ic-import-old"
  os.execute('rm -rf "' .. home .. '"')
  oldData(home .. "/aard-invclean-data")
  local fm = IG.fresh("import-old", { home = home, keepHome = true, settle = false,
    globals = { invclean = oldInvclean() } })
  fm:run()
  c.eq(occurrences(IG.out(fm), "imported from"), 0)
  c.eq(IG.readFile(home .. "/aard-scripts-data/invclean-import.lua"), nil, "not marked: it runs once it is uninstalled")
  local fm2 = IG.fresh("import-none", { settle = false })
  fm2:run()
  c.eq(occurrences(IG.out(fm2), "imported from"), 0, "no old folder: no line")
end)
