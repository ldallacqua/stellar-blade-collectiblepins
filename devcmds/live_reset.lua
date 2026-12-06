-- Resets the maxima kept by live.stats() (longest pass, GC freed in it, peak heap), to start a
-- measuring window; read them later with live_cost.lua.
local s = live.stats()
s.maxPassMs, s.maxGcFreedKB, s.maxAt, s.maxHeapKB = 0, 0, "", 0
out("máximos zerados; listas", tostring(s.envLists), "relógio", string.format("%.0f", os.clock()))
