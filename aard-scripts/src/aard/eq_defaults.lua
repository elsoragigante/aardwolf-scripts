-- aard.eq_defaults: the default settings the eq modules fall back on when a
-- config table lacks a key (the role inveq.config played in aard-inveq).
-- Lua 5.1, no Mudlet APIs. The settings themselves live in aard.config.
return require("aard.config").defaults()
