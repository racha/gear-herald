-- Per-item corrections the build rules cannot express (docs/DATA.md "Overrides"). Applied last, after every rule; the build
-- prints how many it applied and stops on an entry without a why.
--   [itemID] = { hide = true, why = "..." }      drop the item
--   [itemID] = { src = { ... }, why = "..." }    replace its sources (same fields as Items.lua)
--   [itemID] = { rl = n, why = "..." }           set its required level
return {}
