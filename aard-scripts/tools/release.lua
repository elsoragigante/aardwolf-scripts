-- Release pre-flight for aard-scripts. Run from the repository root:
--   luajit aard-scripts/tools/release.lua v0.3.0-beta.1
-- Checks, in order: the working tree is clean, the branch is main, local main
-- equals origin/main (after a `git fetch origin`), every package's tests
-- pass, the packager version has a CHANGELOG entry, the tag matches the
-- version, the tag does not exist yet, the package builds with it, and the
-- release notes (tools/notes.lua) begin with docs/guide.md; a preview of the
-- notes is written to the ignored aard-scripts/build/release-notes.md.
-- Then prints the `git tag` and `git push origin <tag>` commands to run.
-- It never tags, pushes or changes a tracked file by itself (the test build
-- goes to the ignored aard-scripts/build/). Policy: docs/releasing.md.
local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
package.path = here .. "/?.lua;" .. package.path
local packager = require("packager")
local notes = require("notes")

local PACKAGES = { "aard-scripts", "aard-inveq", "aard-invclean", "aard-baseui" }

local function sh(cmd)
  local p = assert(io.popen(cmd .. " 2>&1"))
  local out = p:read("*a")
  local ok, _, code = p:close()
  -- LuaJIT 2.1 returns (true|nil, "exit", code); Lua 5.1 returns only true
  if code == nil then code = ok and 0 or 1 end
  return (string.gsub(out, "%s+$", "")), code
end

local failures = 0
local function check(name, ok, detail)
  local shown = not ok and detail and detail ~= ""
  print((ok and "ok    " or "FAIL  ") .. name .. (shown and ("\n      " .. detail) or ""))
  if not ok then failures = failures + 1 end
  return ok
end

local tag = arg and arg[1]
if not tag or tag == "" or arg[2] then
  io.stderr:write("usage: luajit aard-scripts/tools/release.lua v<version>[-beta.N]\n")
  os.exit(2)
end

-- Run from the repository root, whatever the current directory.
local top, code = sh("git -C '" .. here .. "' rev-parse --show-toplevel")
if code ~= 0 then io.stderr:write("not in a git repository: " .. top .. "\n") os.exit(2) end
local function git(args) return sh("git -C '" .. top .. "' " .. args) end

local status = git("status --porcelain")
check("working tree clean", status == "", status)

local branch = git("rev-parse --abbrev-ref HEAD")
check("on main", branch == "main", "on " .. branch)

local fetchOut, fetchCode = git("fetch origin --quiet")
if check("git fetch origin", fetchCode == 0, fetchOut) then
  local localSha = git("rev-parse main")
  local remoteSha = git("rev-parse origin/main")
  check("local main equals origin/main", localSha == remoteSha,
    "main " .. localSha .. ", origin/main " .. remoteSha .. " (push or pull first)")
end

for _, pkg in ipairs(PACKAGES) do
  local runner = top .. "/" .. pkg .. "/tests/run.lua"
  local f = io.open(runner, "r")
  if f then
    f:close()
    local out, c = sh("luajit '" .. runner .. "'")
    local summary = string.match(out, "[^\n]*$")
    check("tests: " .. pkg .. (c == 0 and (" (" .. summary .. ")") or ""), c == 0, out)
  end
end

local version = packager.VERSION
local changelog = io.open(top .. "/aard-scripts/CHANGELOG.md", "r")
local text = changelog and changelog:read("*a") or ""
if changelog then changelog:close() end
local heading = "\n## [" .. version .. "]"
check("CHANGELOG.md has an entry for " .. version,
  string.find("\n" .. text, heading, 1, true) ~= nil,
  "add a \"## [" .. version .. "] - <date>\" section to aard-scripts/CHANGELOG.md")

local base, pre, full = packager.parseVersion(tag)
local tagOk = check("tag form v<X.Y.Z>[-alpha.N|-beta.N|-rc.N]",
  base ~= nil and string.sub(tag, 1, 1) == "v",
  base and "the tag must start with v" or pre)
if tagOk then
  check("tag " .. tag .. " matches VERSION " .. version, base == version,
    "the tag gives " .. base .. "; bump VERSION in tools/packager.lua (with a CHANGELOG entry) or tag v" .. version)
  local localTag = git("tag --list '" .. tag .. "'")
  check("tag " .. tag .. " does not exist locally", localTag == "", "delete it or pick the next number")
  local remoteTag, rc = git("ls-remote --tags origin 'refs/tags/" .. tag .. "'")
  check("tag " .. tag .. " does not exist on origin", rc == 0 and remoteTag == "",
    rc == 0 and remoteTag or ("ls-remote failed: " .. remoteTag))
  local out, c = sh("luajit '" .. top .. "/aard-scripts/tools/build.lua' --version '" .. full .. "'")
  check("builds as aard-scripts-" .. full .. ".mpackage", c == 0, out)
  local okNotes, text = pcall(notes.forVersion, top .. "/aard-scripts", full)
  local guide = packager.guide(top .. "/aard-scripts")
  if check("release notes begin with docs/guide.md (preview: aard-scripts/build/release-notes.md)",
    okNotes and string.sub(text, 1, #(string.gsub(guide, "%s+$", ""))) == string.gsub(guide, "%s+$", ""),
    tostring(text)) then
    local f = io.open(top .. "/aard-scripts/build/release-notes.md", "w")
    if f then f:write(text) f:close() end
  end
end

print("")
if failures > 0 then
  print(failures .. " check(s) failed: do not tag.")
  os.exit(1)
end
print("All checks passed. To release " .. tag .. (pre and " (pre-release)" or "") .. ", run:")
print("")
print("  git tag -a " .. tag .. " -m \"aard-scripts " .. full .. "\"")
print("  git push origin " .. tag)
print("")
print("Then watch the Actions tab (workflow \"release\"). This script tagged and pushed nothing.")
