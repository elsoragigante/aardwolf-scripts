-- aard.ic_config: the defaults the ported invclean modules fall back on
-- when no config is passed (aard-invclean's invclean.config). The settings
-- themselves live in aard.config (SPECS, the invclean section). Lua 5.1.
-- actionTimeout (3 s, the reply timeout of an action) is fixed on purpose:
-- it is not a setting.
local cfg = require("aard.config").defaults()
cfg.actionTimeout = 3
return cfg
