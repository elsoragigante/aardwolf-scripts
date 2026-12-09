-- aard.ic_plan (ported from aard-invclean 0.5.0, invclean.plan): the plan (read-only). Lua 5.1, no Mudlet APIs.
--
--   plan.select(inventory, rules, cache, max)
--       -> { fetch = { item, ... }, needed, cached, left }
--          which top-level items need `invdetails`, minus the cached ones,
--          capped at `max` (left = how many were not taken)
--   plan.model(scan, opts) -> data model (tested directly)
--       opts = { rules, lookup = function(item) -> details or nil,
--                level = character level or nil, deepNotes = { "...", ... },
--                marks = { ["<id>"] = entry } (invclean.marks), now = seconds,
--                cleanGear = bool, cleanReview = bool,
--                inveq = invclean.gear info (0.5.0): when available, its
--                  candidates make GEAR-CANDIDATE and the plan shows that
--                  section; otherwise the plan is 0.4.0's,
--                cleanSkipCandidates = bool, gearLevelMargin = n }
--   plan.build(model, { all = bool, links = bool, only = { "REFUSED", ... } })
--       -> colored lines (invclean.report style). With links, segments carry
--       `link`:
--         { batch = "clean" | "dispose" | "markall" }   opens a confirmation screen
--         { kind = "keep"|"mark"|"unmark", id = "<digits>" }   one item
--       The glue turns them into echoLink calls; nothing happens until a
--       click, and every click is checked again (invclean.actions).
--       `only` prints just those sections (no title, top links or footer).
--
-- Only top-level inventory items are classified. Items inside containers are
-- listed (Session 1 style) under "In bags (not planned)"; keys are counted.
-- model.index maps "<id>" -> snapshot { id, name, level, type } of every
-- top-level item: a link click acts only on an id found there.
local classify = require("aard.ic_classify")
local rulesmod = require("aard.ic_rules")
local report = require("aard.ic_report")
local itemdata = require("aard.itemdata")
local actions = require("aard.ic_actions")

local M = {}

function M.select(inventory, rules, cache, max)
  local out = { fetch = {}, needed = 0, cached = 0, left = 0 }
  for _, item in ipairs(inventory or {}) do
    if classify.needsDetails(item, rules) then
      out.needed = out.needed + 1
      if cache and cache:get(item) then
        out.cached = out.cached + 1
      elseif max == nil or #out.fetch < max then
        out.fetch[#out.fetch + 1] = item
      else
        out.left = out.left + 1
      end
    end
  end
  return out
end

-- Sections in plan order. `summary` sections print one line unless `all`.
M.SECTIONS = {
  { cat = "SELL", title = "SELL" },
  { cat = "GEAR-CANDIDATE", title = "GEAR - inveq upgrade / empty-slot candidates", inveq = true },
  { cat = "GEAR", title = "GEAR (compare with eqcheck first)" },
  { cat = "REVIEW", title = "REVIEW" },
  { cat = "REFUSED", title = "REFUSED (a shop was not interested; another may buy)" },
  { cat = "UNKNOWN", title = "UNKNOWN (no details yet)" },
  { cat = "MARKED", title = "MARKED FOR DISPOSAL" },
  { cat = "OWNED", title = "OWNED (needs destroy, by hand only)" },
  { cat = "CONSUMABLE", title = "CONSUMABLE", summary = true },
  { cat = "PROTECTED", title = "PROTECTED", summary = true },
  { cat = "KEPT", title = "KEPT", summary = true },
}

M.SUMMARY_NAMES = 3

M.LOOP = "The loop: [keep] what you want, clean up at a shop (sells only), "
  .. "mark what shops refuse, then dispose of the marked items in one go."

-- "2 h ago" style.
function M.ago(seconds)
  if not seconds then return "?" end
  seconds = math.max(0, math.floor(seconds))
  if seconds < 120 then return seconds .. " s ago" end
  if seconds < 7200 then return math.floor(seconds / 60) .. " min ago" end
  if seconds < 172800 then return math.floor(seconds / 3600) .. " h ago" end
  return math.floor(seconds / 86400) .. " days ago"
end

-- The fields shown for an entry in each category; entries whose shown
-- fields (and allowed links) are all equal collapse into one with a count.
local function entryFor(cat, item, details, verdict, opts)
  local e = { name = item.name, reason = verdict.reason, count = 1, ids = { item.id },
    allowed = actions.allowedSet(item, details, verdict) }
  if cat == "SELL" then
    e.level = item.level
    e.value = details and details.value
  elseif cat == "OWNED" then
    e.owner = details and details.owner
  elseif cat == "GEAR-CANDIDATE" then
    e.level = item.level
    e.score = verdict.candidate and verdict.candidate.score or (details and details.score)
    e.above = (opts.level ~= nil and item.level ~= nil and item.level > opts.level) or nil
  elseif cat == "GEAR" then
    e.wearloc = details and details.wearloc
    e.level = item.level
    e.score = details and details.score
    e.above = (opts.level ~= nil and item.level ~= nil and item.level > opts.level) or nil
  elseif cat == "REVIEW" then
    e.typeName = item.typeName or itemdata.typeName(item.type)
  elseif cat == "REFUSED" then
    e.keeper = verdict.keeper
    e.when = verdict.time and opts.now and M.ago(opts.now - verdict.time) or nil
  end
  return e
end

local function collapseKey(e)
  local parts = { e.name, tostring(e.level), tostring(e.value), tostring(e.owner),
    tostring(e.wearloc), tostring(e.score), tostring(e.above), tostring(e.typeName),
    tostring(e.reason), tostring(e.keeper), tostring(e.when) }
  local kinds = {}
  for k in pairs(e.allowed) do kinds[#kinds + 1] = k end
  table.sort(kinds)
  for _, k in ipairs(kinds) do parts[#parts + 1] = k .. "=" .. tostring(e.allowed[k]) end
  return table.concat(parts, "\0")
end

function M.model(scan, opts)
  opts = opts or {}
  local rules = opts.rules or rulesmod.defaults()
  local lookup = opts.lookup or function() return nil end
  local inveq = opts.inveq
  if type(inveq) ~= "table" or not inveq.available then inveq = nil end
  local ctx = { rules = rules, lookup = lookup, marks = opts.marks, candidates = inveq and inveq.byId }
  local model = { status = scan and scan.status, sections = {}, counts = {}, errors = {},
    notes = {}, bags = { count = 0, groups = {} }, keys = 0, level = opts.level,
    index = {}, batch = { clean = 0, dispose = 0, markall = 0 },
    inveq = inveq and { unchecked = inveq.unchecked or {}, count = inveq.count } or nil }
  local index = {}
  for _, cat in ipairs(classify.CATEGORIES) do
    model.sections[cat] = {}
    model.counts[cat] = 0
    index[cat] = {}
  end
  if not scan then return model end
  for _, e in ipairs(scan.errors or {}) do model.errors[#model.errors + 1] = e end
  for _, n in ipairs(opts.deepNotes or {}) do model.notes[#model.notes + 1] = n end

  for _, item in ipairs(scan.inventory or {}) do
    local details = lookup(item)
    local verdict = actions.verdict(item, details, ctx)
    local cat = verdict.category
    local e = entryFor(cat, item, details, verdict, opts)
    local idstr = actions.idString(item.id)
    if idstr then model.index[idstr] = actions.snapshot(item) end
    local k = collapseKey(e)
    local existing = index[cat][k]
    if existing then
      existing.count = existing.count + 1
      existing.ids[#existing.ids + 1] = item.id
    else
      index[cat][k] = e
      local list = model.sections[cat]
      list[#list + 1] = e
    end
    model.counts[cat] = model.counts[cat] + 1
  end
  local bopts = { cleanGear = opts.cleanGear, cleanReview = opts.cleanReview,
    cleanSkipCandidates = opts.cleanSkipCandidates, gearLevelMargin = opts.gearLevelMargin,
    level = opts.level }
  for batch in pairs(model.batch) do
    model.batch[batch] = #actions.candidates(batch, scan, ctx, bopts)
  end

  local inBags = {}
  for _, c in ipairs(scan.containers or {}) do
    for _, item in ipairs(c.items or {}) do inBags[#inBags + 1] = item end
  end
  model.bags.count = #inBags
  model.bags.groups = report.group(inBags, nil)
  model.keys = #(scan.keys or {})
  return model
end

---------------------------------------------------------------------------
-- Console lines.

M.COLORS = {
  title = "white", section = "cyan", item = "green", count = "yellow", note = "grey",
  warn = "red", value = "yellow", link = "cyan",
}
local C = M.COLORS
local seg = report.seg

local function nameSegs(e)
  local line = { seg("  " .. e.name, C.item) }
  if e.count > 1 then line[#line + 1] = seg(" x" .. e.count, C.count) end
  return line
end

local function entryLine(cat, e)
  local line = nameSegs(e)
  local function add(text, color) line[#line + 1] = seg(text, color or C.note) end
  if cat == "SELL" then
    add("  lvl " .. tostring(e.level))
    add("  list value " .. (e.value and tostring(e.value) or "?"), C.value)
    add("  (" .. e.reason .. ")")
  elseif cat == "OWNED" then
    add("  owner " .. tostring(e.owner))
  elseif cat == "GEAR-CANDIDATE" then
    add("  lvl " .. tostring(e.level))
    add("  score " .. (e.score and tostring(e.score) or "?"))
    add("  " .. tostring(e.reason), C.value)
    if e.above then add("  (above your level)", C.warn) end
  elseif cat == "GEAR" then
    add("  " .. (e.wearloc or "?"))
    add("  lvl " .. tostring(e.level))
    add("  score " .. (e.score and tostring(e.score) or "?"))
    if e.above then add("  (above your level)", C.warn) end
  elseif cat == "REVIEW" then
    add("  " .. tostring(e.typeName))
  elseif cat == "REFUSED" then
    add("  refused by " .. tostring(e.keeper) .. (e.when and (", " .. e.when) or ""))
  else
    add("  (" .. e.reason .. ")")
  end
  return line
end

-- Per-item links, only where check() allows them. A link acts on ONE item:
-- the entry's first id.
M.LINK_KINDS = {
  SELL = { "keep", "mark" }, ["GEAR-CANDIDATE"] = { "keep", "mark" }, GEAR = { "keep", "mark" }, REVIEW = { "keep", "mark" },
  REFUSED = { "keep", "mark" }, UNKNOWN = { "keep", "mark" },
  MARKED = { "unmark", "keep" },
}
M.LINK_LABEL = { keep = "[keep]", mark = "[mark for disposal]", unmark = "[unmark]" }
local HINT = { keep = "keep", mark = "mark for disposal (sends nothing)", unmark = "remove the disposal mark of" }

local function addLinks(line, cat, e)
  local kinds = M.LINK_KINDS[cat]
  if not kinds then return end
  local id = actions.idString(e.ids[1])
  if not id then return end
  for _, k in ipairs(kinds) do
    if e.allowed[k] then
      local hint = string.format("%s %s (id %s)%s", HINT[k], e.name, id,
        e.count > 1 and (", one of " .. e.count) or "")
      line[#line + 1] = seg(" ", nil)
      line[#line + 1] = { text = M.LINK_LABEL[k], color = C.link, link = { kind = k, id = id }, hint = hint }
    end
  end
end

local function shortName(e)
  return e.name .. (e.count > 1 and (" x" .. e.count) or "")
end

local function addSection(add, model, s, opts)
  if s.inveq and not model.inveq then return end
  local list = model.sections[s.cat] or {}
  local header = s.title .. " (" .. (model.counts[s.cat] or 0) .. ")"
  if s.summary and not opts.all then
    local line = { seg(header, C.section) }
    if #list > 0 then
      local names = {}
      for i = 1, math.min(#list, M.SUMMARY_NAMES) do names[#names + 1] = shortName(list[i]) end
      local text = ": " .. table.concat(names, ", ")
      if #list > M.SUMMARY_NAMES then text = text .. ", ..." end
      line[#line + 1] = seg(text, C.note)
    end
    add(line)
    return
  end
  local h = { seg(header, C.section) }
  local n = model.batch and model.batch.markall or 0
  if opts.links and s.cat == "REFUSED" and n > 0 then
    h[#h + 1] = seg(" ", nil)
    h[#h + 1] = { text = "[mark all " .. n .. " for disposal]", color = C.link,
      link = { batch = "markall" }, hint = "list them first; marking sends nothing" }
  end
  add(h)
  for _, e in ipairs(list) do
    local line = entryLine(s.cat, e)
    if opts.links then addLinks(line, s.cat, e) end
    add(line)
  end
  if s.inveq and #model.inveq.unchecked > 0 then
    add({ seg("  inveq could not check: " .. table.concat(model.inveq.unchecked, ", "), C.warn) })
  end
end

function M.build(model, opts)
  opts = opts or {}
  local lines = {}
  local function add(line) lines[#lines + 1] = line end
  if opts.only then
    local want = {}
    for _, c in ipairs(opts.only) do want[c] = true end
    for _, s in ipairs(M.SECTIONS) do
      if want[s.cat] then addSection(add, model, s, opts) end
    end
    return lines
  end
  add({ seg("invclean plan (read-only)", C.title) })
  if model.status ~= "ok" then add({ seg("scan " .. tostring(model.status), C.warn) }) end
  if opts.links then
    add({ { text = "[clean up: sell everything eligible]", color = C.link, link = { batch = "clean" },
        hint = "list what would be sold first (" .. model.batch.clean .. " now); nothing is sent until you confirm" },
      seg("  "),
      { text = "[dispose marked (" .. model.batch.dispose .. ")]", color = C.link, link = { batch = "dispose" },
        hint = "list the marked items first; nothing is sent until you confirm" } })
    add({ seg(M.LOOP, C.note) })
  end

  for _, s in ipairs(M.SECTIONS) do addSection(add, model, s, opts) end

  add({ seg("In bags (not planned): " .. model.bags.count .. " item"
    .. (model.bags.count == 1 and "" or "s"), C.section) })
  report.addGroups(add, model.bags.groups, "  ")
  add({ seg("Keys on the keyring (not planned): " .. model.keys, C.section) })

  for _, n in ipairs(model.notes) do add({ seg("note: " .. n, C.warn) }) end
  for _, e in ipairs(model.errors) do add({ seg("error: " .. e, C.warn) }) end
  local parts = {}
  for _, s in ipairs(M.SECTIONS) do
    if model.inveq or not s.inveq then
      parts[#parts + 1] = s.cat .. " " .. (model.counts[s.cat] or 0)
    end
  end
  add({ seg("Totals: " .. table.concat(parts, ", "), C.title) })
  add({ seg("Read-only: the plan sent nothing but invdata/keyring/invdetails. "
    .. "Links act only when clicked.", C.title) })
  return lines
end

M.plain = report.plain

return M
