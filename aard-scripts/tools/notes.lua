-- The GitHub release notes of aard-scripts. Lua 5.1, used by
-- .github/workflows/release.yml, tools/release.lua (a preview in build/) and
-- tests/test_guide.lua. Not shipped to Mudlet.
--
-- The notes are, in order: docs/guide.md (the quick-start guide, the single
-- source also used by `aard guide` and the root README.md), the CHANGELOG
-- section of the version, and the install paragraph.
--
-- As a command (from the repository root; writes the notes to stdout):
--   luajit aard-scripts/tools/notes.lua <full version> [owner/repo]
-- The CHANGELOG section is "## [<full>]" if there is one, else "## [X.Y.Z]";
-- with neither, the commit subjects touching aard-scripts/ since the previous
-- tag (git) stand in for it.
local M = {}

M.DEFAULT_REPO = "elsoragigante/aardwolf-scripts"

-- The body of the CHANGELOG section "## [<version>]" (up to the next
-- "## [" heading), leading blank lines and trailing whitespace removed; nil
-- when there is none or it is empty.
function M.section(changelog, version)
  local head = "## [" .. version .. "]"
  local out, on = {}, false
  for line in string.gmatch(tostring(changelog or "") .. "\n", "([^\n]*)\n") do
    if string.sub(line, 1, 4) == "## [" then
      if on then break end
      if string.sub(line, 1, #head) == head then on = true end
    elseif on then
      if #out > 0 or string.find(line, "%S") then out[#out + 1] = line end
    end
  end
  local s = string.gsub(table.concat(out, "\n"), "%s+$", "")
  if s == "" then return nil end
  return s
end

function M.install(repo)
  repo = repo or M.DEFAULT_REPO
  return table.concat({
    "## Install",
    "",
    "1. Download the `.mpackage` file below (the `.sha256` file holds its checksum).",
    "2. In Mudlet: **Package Manager → Install**, pick the file. `aard help` answers; `aard guide` prints the steps above.",
    "3. **Updating:** Mudlet refuses to install a package that is already installed, so uninstall `aard-scripts` in the Package Manager first, then install the new file. Your settings in `aard-scripts-data/` are kept.",
    "4. **Coming from the old standalone packages:** uninstall `aard-inveq` and `aard-invclean` and restart Mudlet; their settings and data are imported once. See the [aard-scripts README](https://github.com/" .. repo .. "/blob/main/aard-scripts/README.md).",
    "",
    "aard-scripts is an unofficial third-party script, not made or endorsed by Aardwolf. It sends read-only commands on its own; commands that change anything (`wear <id>`, invclean's `sell`/`keep`/`drop`/`sacrifice <id>`) are sent only on your click or confirmation, each after a fresh read of that item.",
  }, "\n")
end

-- opts: guide (docs/guide.md's text), changelog (CHANGELOG.md's text), full
-- ("0.3.1-beta.1"), base ("0.3.1"), repo ("owner/name"), fallback (a function
-- returning the text used when there is no CHANGELOG section).
function M.build(opts)
  local guide = string.gsub(opts.guide, "%s+$", "")
  local notes = M.section(opts.changelog, opts.full)
    or (opts.base and M.section(opts.changelog, opts.base))
    or (opts.fallback and opts.fallback())
    or ("No CHANGELOG entry for " .. tostring(opts.base or opts.full) .. ".")
  return guide .. "\n\n" .. notes .. "\n\n" .. M.install(opts.repo) .. "\n"
end

local function readFile(path)
  local f = assert(io.open(path, "rb"), "cannot read " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

-- The notes for a version, read from an aard-scripts folder.
function M.forVersion(root, full, repo, fallback)
  local base = string.match(full, "^v?(%d+%.%d+%.%d+)")
  return M.build{
    guide = readFile(root .. "/docs/guide.md"),
    changelog = readFile(root .. "/CHANGELOG.md"),
    full = string.match(full, "^v?(.*)$"), base = base, repo = repo, fallback = fallback,
  }
end

-- The command (only when run as a script, not when required).
if arg and arg[0] and string.match(arg[0], "notes%.lua$") then
  local full = arg[1]
  if not full or full == "" then
    io.stderr:write("usage: luajit aard-scripts/tools/notes.lua <version> [owner/repo]\n")
    os.exit(2)
  end
  local here = string.match(arg[0], "^(.*)[/\\]") or "."
  local root = here .. "/.."
  local function fallback()
    local function sh(cmd)
      local p = io.popen(cmd .. " 2>/dev/null")
      if not p then return "" end
      local s = p:read("*a") or ""
      p:close()
      return (string.gsub(s, "%s+$", ""))
    end
    local prev = sh("git describe --tags --abbrev=0 --match 'v*' HEAD^")
    local range = prev ~= "" and (prev .. "..HEAD") or "HEAD"
    local log = sh("git log --no-merges --format='- %s' " .. range .. " -- '" .. root .. "'")
    local base = string.match(full, "^v?(%d+%.%d+%.%d+)") or full
    return "No CHANGELOG entry for " .. base .. ". Commits" .. (prev ~= "" and (" since " .. prev) or "")
      .. ":\n\n" .. log
  end
  io.write(M.forVersion(root, full, arg[2], fallback))
end

return M
