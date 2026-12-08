-- Plain Lua 5.1 test runner (no busted needed).
-- Run from anywhere:  luajit aard-inveq/tests/run.lua   (or lua5.1 ...)
-- Exit code 0 when every test passes, 1 otherwise.

local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = root .. "/src/?.lua;" .. here .. "/?.lua;" .. root .. "/tools/?.lua;" .. package.path

local T = require("testlib")
T.root = root

local files = {
  "test_colors",
  "test_wearable",
  "test_itemdata",
  "test_compare",
  "test_invdetails",
  "test_slots",
  "test_analyze",
  "test_deep",
  "test_report",
  "test_screen",
  "test_levelwatch",
  "test_config",
  "test_capture",
  "test_scan",
  "test_recorder",
  "test_glue",
  "test_api",
  "test_dualwield",
}
for _, name in ipairs(files) do
  T.file(name)
  require(name)
end

os.exit(T.report() and 0 or 1)
