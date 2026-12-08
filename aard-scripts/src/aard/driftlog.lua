-- aard.driftlog: write drift reports to <profile>/aard-scripts-data/drift.log
-- so gaps in invmon coverage can be studied later. Lua 5.1 (standard io and
-- os only, no Mudlet APIs).
--
--   driftlog.format(report, events, now, label) -> text
--   driftlog.append(path, text, maxBytes)        -> true | nil, err
-- The log is rotated to drift.log.1 when it grows past maxBytes.
local util = require("aard.util")
local invmon = require("aard.invmon")

local M = {}

local function itemLine(prefix, it)
  return string.format("  %s %s %s lvl %s type %s flags '%s'%s", prefix, util.idString(it.id),
    tostring(it.name), tostring(it.level), tostring(it.type), tostring(it.flagString or ""),
    it.expected and " (was dirty)" or "")
end

function M.format(report, events, now, label)
  local out = {}
  out[#out + 1] = string.format("=== %s %s: %d added, %d removed, %d changed%s",
    os.date("%Y-%m-%d %H:%M:%S", math.floor(now or os.time())), label or "drift",
    #(report.added or {}), #(report.removed or {}), #(report.changed or {}),
    report.rescanned and " (full rescan)" or "")
  for _, it in ipairs(report.added or {}) do out[#out + 1] = itemLine("+", it) end
  for _, it in ipairs(report.removed or {}) do out[#out + 1] = itemLine("-", it) end
  for _, c in ipairs(report.changed or {}) do
    local b, a = c.before or {}, c.after or {}
    out[#out + 1] = string.format("  ~ %s %s: %s (flags '%s' -> '%s', level %s -> %s, loc %s)%s",
      util.idString(c.id), tostring(c.name), table.concat(c.fields or {}, ","),
      tostring(b.flagString), tostring(a.flagString), tostring(b.level), tostring(a.level),
      b.containerId and ("bag " .. util.idString(b.containerId))
        or (b.onKeyring and "keyring") or ((b.wearloc or -1) ~= -1 and "worn") or "carried",
      c.expected and " (was dirty)" or "")
  end
  out[#out + 1] = string.format("  last %d events:", #(events or {}))
  for _, e in ipairs(events or {}) do
    out[#out + 1] = "    " .. invmon.describe(e) .. "  [" .. tostring(e.text) .. "]"
  end
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

function M.append(path, text, maxBytes)
  local ok, err = pcall(function()
    local f = io.open(path, "rb")
    if f then
      local size = f:seek("end")
      f:close()
      if maxBytes and size and size > maxBytes then
        os.remove(path .. ".1")
        os.rename(path, path .. ".1")
      end
    end
    local w = assert(io.open(path, "ab"))
    w:write(text)
    w:write("\n")
    w:close()
  end)
  if not ok then return nil, tostring(err) end
  return true
end

return M
