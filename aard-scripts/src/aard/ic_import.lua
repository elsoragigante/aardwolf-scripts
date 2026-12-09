-- aard.ic_import: the one-time import of aard-invclean 0.5.0's data
-- (Session C). Lua 5.1, no Mudlet APIs (plain io).
--
--   local lines, warnings = icimport.run{
--     oldDir = "<profile>/aard-invclean-data",
--     newDir = "<profile>/aard-scripts-data",
--     configPath = newDir .. "/config.lua",     -- the user's new settings (they win)
--     store = newDir .. "/invclean-import.lua", -- written once: the import marker
--     cfg = the live settings table,            -- adopted keys are applied to it
--     mkdir = function() end,                   -- creates newDir
--   }
--
-- Once (while `store` does not exist and the old folder has anything):
--   config.lua : keys of aard.config.INVCLEAN_KEYS that the new config.lua
--                does not set (validated like any setting), kept in `store`
--   rules.lua, marks.lua, cache.lua : copied byte for byte when they load
--                cleanly and the new folder has no such file yet
-- The old files are only read, never written. A file that does not load (a
-- syntax error, a wrong format, bad entries) gives ONE warning line and is
-- skipped. Returns at most one message line (what was imported) and the
-- warnings. Later runs only read `store` back into cfg.
local config = require("aard.config")
local rulesmod = require("aard.ic_rules")
local marksmod = require("aard.ic_marks")
local cachemod = require("aard.ic_cache")

local M = {}

M.FILES = { "rules.lua", "marks.lua", "cache.lua" }

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

local function writeText(path, text)
  local f, err = io.open(path, "wb")
  if not f then return false, err end
  f:write(text)
  f:close()
  return true
end

-- Whether an old file loads cleanly: ok, detail (for the message) or
-- false, why (for the warning).
local CHECK = {
  ["rules.lua"] = function(path)
    local ok, r, msg = pcall(rulesmod.load, path)
    if not ok then return false, tostring(r) end
    if msg then return false, msg end
    return true, nil
  end,
  ["marks.lua"] = function(path)
    local ok, m, warn = pcall(marksmod.load, path)
    if not ok then return false, tostring(m) end
    if warn then return false, warn end
    local n = m:count()
    return true, n .. " mark" .. (n == 1 and "" or "s")
  end,
  ["cache.lua"] = function(path)
    local ok, c, warn = pcall(cachemod.load, path)
    if not ok then return false, tostring(c) end
    if warn then return false, warn end
    local n = c:count()
    return true, n .. " item" .. (n == 1 and "" or "s")
  end,
}

function M.run(o)
  local lines, warnings = {}, {}
  local mkdir = o.mkdir or function() end
  local overrides = config.readOverrideFile(o.configPath)
  if type(overrides) ~= "table" then overrides = nil end
  local imported, names, warns, first, storeText = config.importFrom(overrides, o.oldDir .. "/config.lua",
    o.store, config.INVCLEAN_KEYS, "aard-invclean", function(p, t) mkdir() return writeText(p, t) end, true)
  for _, w in ipairs(warns) do warnings[#warnings + 1] = w end
  if overrides then
    -- the user's own config.lua always wins over the stored import
    for k in pairs(overrides) do imported[k] = nil end
  end
  if o.cfg then
    for _, w in ipairs(config.apply(o.cfg, imported)) do warnings[#warnings + 1] = w end
  end
  if not first then return lines, warnings end

  local anything = exists(o.oldDir .. "/config.lua")
  local done, kept = {}, {}
  if #names > 0 then done[#done + 1] = "settings (" .. table.concat(names, ", ") .. ")" end
  for _, name in ipairs(M.FILES) do
    local old = o.oldDir .. "/" .. name
    if exists(old) then
      anything = true
      local new = o.newDir .. "/" .. name
      if exists(new) then
        kept[#kept + 1] = name
      else
        local ok, detail = CHECK[name](old)
        if not ok then
          warnings[#warnings + 1] = "aard-invclean-data/" .. name .. " not imported (it did not load: "
            .. (string.gsub(tostring(detail), "[\r\n]+", " ")) .. ")"
        else
          local text = readAll(old)
          mkdir()
          local wrote, err = text and writeText(new, text)
          if wrote then
            done[#done + 1] = name .. (detail and (" (" .. detail .. ")") or "")
          else
            warnings[#warnings + 1] = "could not write " .. new .. ": " .. tostring(err)
          end
        end
      end
    end
  end
  if not anything then return lines, warnings end
  mkdir()
  local ok, err = writeText(o.store, storeText)
  if not ok then
    warnings[#warnings + 1] = "could not save the aard-invclean import marker (" .. tostring(err) .. ")"
  end
  local text = "imported from aard-invclean-data: " .. (#done > 0 and table.concat(done, ", ") or "nothing")
  if #kept > 0 then text = text .. "; kept the ones already in aard-scripts-data: " .. table.concat(kept, ", ") end
  lines[#lines + 1] = text .. " (the old files are unchanged)"
  return lines, warnings
end

return M
