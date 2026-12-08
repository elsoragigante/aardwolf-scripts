-- invclean.report: the inventory report. Lua 5.1, no Mudlet APIs.
--
--   report.model(scanResult, config) -> data model (tested directly)
--   report.build(model, config)      -> colored lines for the console
--   report.plain(lines)              -> the colored lines as plain strings
--
-- Model:
-- {
--   status, errors,
--   groups = { { type, typeName, count, entries = { entry, ... } }, ... }
--            ordered by type number; entries in inventory order
--   keys   = { { id, name, level, timer, timeText, warn }, ... } soonest first
--   totals = { carried, kept, unkept, inContainers, keys }
-- }
-- entry = { name, level, count, kept, flags = "GH", ids = { ... },
--           contents = { status, count, groups } (containers only) }
-- Entries with the same clean name, level and flag letters are merged
-- (count 2, shown "x2"). Containers are never merged: each has its contents.
local itemdata = require("invclean.itemdata")

local M = {}

-- Mudlet color_table names, the same palette as aard-inveq's report.
M.COLORS = {
  title = "white", group = "cyan", item = "green", count = "yellow", kept = "white",
  note = "grey", warn = "red", key = "green",
}
local C = M.COLORS

-- Short flags shown next to an item (K is shown separately as "(K)").
M.SHORT_FLAGS = { "N", "G", "H", "M", "C" }

local function shortFlags(item)
  local out = {}
  for _, f in ipairs(M.SHORT_FLAGS) do
    if item.flags and item.flags[f] then out[#out + 1] = f end
  end
  return table.concat(out)
end

-- 1194215 -> "13 d 19:43". -1 / nil -> "no timer".
function M.formatTime(seconds)
  if not seconds or seconds < 0 then return "no timer" end
  local d = math.floor(seconds / 86400)
  local rest = seconds - d * 86400
  local h = math.floor(rest / 3600)
  local m = math.floor((rest - h * 3600) / 60)
  return string.format("%d d %02d:%02d", d, h, m)
end

local function isKept(item) return item.flags and item.flags.K == true end

-- Group a list of items by type, merging identical entries.
-- containerContents: { [container id] = { status, items } } (top level only)
function M.group(items, containerContents)
  local byType, order = {}, {}
  for _, item in ipairs(items or {}) do
    local g = byType[item.type]
    if not g then
      g = { type = item.type, typeName = item.typeName or itemdata.typeName(item.type),
        count = 0, entries = {}, index = {} }
      byType[item.type] = g
      order[#order + 1] = item.type
    end
    g.count = g.count + 1
    local flags = shortFlags(item)
    local kept = isKept(item)
    local isContainer = containerContents ~= nil and item.type == itemdata.CONTAINER
    local key = item.name .. "\0" .. tostring(item.level) .. "\0" .. flags .. "\0" .. tostring(kept)
    local entry = (not isContainer) and g.index[key] or nil
    if entry then
      entry.count = entry.count + 1
      entry.ids[#entry.ids + 1] = item.id
    else
      entry = { name = item.name, level = item.level, count = 1, kept = kept, flags = flags,
        ids = { item.id } }
      if isContainer then
        local c = containerContents[item.id]
        if c then
          entry.contents = { status = c.status, count = #(c.items or {}),
            groups = M.group(c.items or {}, nil) }
        else
          entry.contents = { status = "not read", count = 0, groups = {} }
        end
      end
      g.entries[#g.entries + 1] = entry
      if not isContainer then g.index[key] = entry end
    end
  end
  table.sort(order)
  local out = {}
  for _, t in ipairs(order) do
    byType[t].index = nil
    out[#out + 1] = byType[t]
  end
  return out
end

function M.model(scan, config)
  config = config or {}
  local warnSeconds = (tonumber(config.keyWarnDays) or 3) * 86400
  local model = { status = scan and scan.status, errors = {}, groups = {}, keys = {},
    totals = { carried = 0, kept = 0, unkept = 0, inContainers = 0, keys = 0 } }
  if not scan then return model end
  for _, e in ipairs(scan.errors or {}) do model.errors[#model.errors + 1] = e end

  local contents = {}
  for _, c in ipairs(scan.containers or {}) do
    contents[c.item.id] = c
    model.totals.inContainers = model.totals.inContainers + #(c.items or {})
  end
  local inv = scan.inventory or {}
  model.groups = M.group(inv, contents)
  model.totals.carried = #inv
  for _, item in ipairs(inv) do
    if isKept(item) then model.totals.kept = model.totals.kept + 1 end
  end
  model.totals.unkept = model.totals.carried - model.totals.kept

  for _, k in ipairs(scan.keys or {}) do
    local t = k.timer
    model.keys[#model.keys + 1] = { id = k.id, name = k.name, level = k.level, timer = t,
      timeText = M.formatTime(t), warn = (t ~= nil and t >= 0 and t < warnSeconds),
      kept = isKept(k), flags = shortFlags(k) }
  end
  -- Soonest first; keys without a timer last; ties by name, then id.
  table.sort(model.keys, function(a, b)
    local ta = (a.timer and a.timer >= 0) and a.timer or math.huge
    local tb = (b.timer and b.timer >= 0) and b.timer or math.huge
    if ta ~= tb then return ta < tb end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  model.totals.keys = #model.keys
  return model
end

---------------------------------------------------------------------------
-- Console lines. A line is an array of segments { text, color }; the glue
-- prints each with fg(color) and echo(text).

local function seg(text, color) return { text = text, color = color } end

local function entrySegs(indent, e)
  local line = { seg(indent .. e.name, C.item) }
  if e.count > 1 then line[#line + 1] = seg(" x" .. e.count, C.count) end
  if e.level and e.level ~= 1 then line[#line + 1] = seg(" lvl " .. e.level, C.note) end
  if e.kept then line[#line + 1] = seg(" (K)", C.kept) end
  if e.flags ~= "" then line[#line + 1] = seg(" [" .. e.flags .. "]", C.note) end
  return line
end

local function addGroups(add, groups, indent)
  for _, g in ipairs(groups) do
    add({ seg(indent .. g.typeName .. " (" .. g.count .. ")", C.group) })
    for _, e in ipairs(g.entries) do
      local line = entrySegs(indent .. "  ", e)
      if e.contents then
        local c = e.contents
        if c.status == "ok" then
          line[#line + 1] = seg("  " .. c.count .. " item" .. (c.count == 1 and "" or "s")
            .. " inside", C.note)
        else
          local why = (c.status == "not read") and "" or (" (" .. tostring(c.status) .. ")")
          line[#line + 1] = seg("  contents not read" .. why, C.warn)
        end
      end
      add(line)
      if e.contents and #e.contents.groups > 0 then
        addGroups(add, e.contents.groups, indent .. "      ")
      end
    end
  end
end

-- For invclean.plan: the Session 1 grouped listing (bag contents).
M.addGroups = addGroups
M.seg = seg

function M.build(model, config)
  config = config or {}
  local lines = {}
  local function add(line) lines[#lines + 1] = line end
  add({ seg("invclean: inventory report (read-only)", C.title) })
  if model.status ~= "ok" then
    add({ seg("scan " .. tostring(model.status), C.warn) })
  end
  if #model.groups == 0 then
    add({ seg("  no carried items read", C.note) })
  end
  addGroups(add, model.groups, "")

  add({ seg("Keys (" .. #model.keys .. ")", C.group) })
  if #model.keys == 0 then add({ seg("  none read", C.note) }) end
  for _, k in ipairs(model.keys) do
    local line = { seg("  " .. string.format("%-11s", k.timeText) .. " ", k.warn and C.warn or C.note),
      seg(k.name, k.warn and C.warn or C.key) }
    if k.level and k.level ~= 1 then line[#line + 1] = seg(" lvl " .. k.level, C.note) end
    if k.warn then line[#line + 1] = seg("  expires soon", C.warn) end
    add(line)
  end

  for _, e in ipairs(model.errors) do add({ seg("error: " .. e, C.warn) }) end
  local t = model.totals
  add({ seg(string.format("Totals: %d carried, %d kept, %d unkept, %d in containers, %d keys",
    t.carried, t.kept, t.unkept, t.inContainers, t.keys), C.title) })
  return lines
end

function M.plain(lines)
  local out = {}
  for i, line in ipairs(lines) do
    local parts = {}
    for _, s in ipairs(line) do parts[#parts + 1] = s.text end
    out[i] = table.concat(parts)
  end
  return out
end

M.HELP = {
  "invclean commands:",
  "  invclean              read invdata, keyring data and each container, then print the report",
  "  invclean deep         also read invdetails for unkept items that need it (cached)",
  "  invclean plan [all]   classify every carried item with your rules (read-only); 'all' expands every section.",
  "                        Links: [sell these N] / [dispose these N] show a confirmation first;",
  "                        [keep] [sell] [dispose] on a line act on that ONE item at once, after a fresh check",
  "  invclean sell         list the SELL items that would be sold (one sell command per object id) and ask to confirm",
  "  invclean dispose      list the DISPOSE items (drop, then sacrifice, by object id) and ask to confirm",
  "  invclean confirm      run the listed batch (checked again first; expires after 60 s)",
  "  invclean cancel       forget the listed batch",
  "  invclean keep <id>    keep one item by its object id (digits only)",
  "  invclean stop         abort a scan or the running actions at once; cancels a pending batch",
  "  invclean log          the action log path and its last 20 lines",
  "  invclean refused [clear]  items a shop refused (planned as DISPOSE); clear forgets them",
  "  invclean rules        show the rules file path and what is loaded (creates it from a template)",
  "  invclean cache [clear] show or clear the invdetails cache",
  "  invclean debug on|off show captured lines and echo what is sent and captured",
  "  invclean help         this list",
  "Only sell/keep/drop/sacrifice <object id> are ever sent; owned items (destroy) stay manual.",
  "Settings: aard-invclean-data/config.lua in the profile folder (keyWarnDays, timeout, sendDelay, deepDelayMs, deepMax, actionDelayMs).",
}

return M
