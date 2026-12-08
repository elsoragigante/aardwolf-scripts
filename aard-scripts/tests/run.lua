-- Plain Lua 5.1 test runner (no busted needed).
-- Run from anywhere:  luajit aard-scripts/tests/run.lua
-- Exit code 0 when every test passes, 1 otherwise.

local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = root .. "/src/?.lua;" .. here .. "/?.lua;" .. root .. "/tools/?.lua;" .. package.path

local T = require("testlib")
T.root = root

local files = {
  "test_prompt",
  "test_config",
  "test_itemdata",
  "test_screen",
  "test_model",
  "test_invmon",
  "test_toggle",
  "test_scan",
  "test_verify",
  "test_engine",
  "test_safety",
  "test_glue",
  "test_build",
}
for _, name in ipairs(files) do
  T.file(name)
  require(name)
end

os.exit(T.report() and 0 or 1)
