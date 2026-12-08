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
  -- aard-inveq 0.5.1's suite, ported (Session B)
  "test_eq_colors",
  "test_eq_wearable",
  "test_eq_itemdata",
  "test_eq_compare",
  "test_eq_invdetails",
  "test_eq_slots",
  "test_eq_analyze",
  "test_eq_deep",
  "test_eq_report",
  "test_eq_screen",
  "test_eq_levelwatch",
  "test_eq_config",
  "test_eq_capture",
  "test_eq_scan",
  "test_eq_recorder",
  "test_eq_glue",
  "test_eq_api",
  "test_eq_dualwield",
  -- Session B: new
  "test_eq_cache",
  "test_eq_wear",
  "test_eq_shim",
}
for _, name in ipairs(files) do
  T.file(name)
  require(name)
end

os.exit(T.report() and 0 or 1)
