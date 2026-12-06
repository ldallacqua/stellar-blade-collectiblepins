-- Read-only: the last and longest live.lua pass, the KB the Lua GC freed inside the longest one (a
-- large number means a GC step, not our work), the peak heap seen at pass start, and how many env
-- actor lists were requested.
local s = live.stats()
out("passada ms", string.format("%.1f", s.passMs), "máx ms", string.format("%.1f", s.maxPassMs),
    "GC na máx KB", string.format("%.0f", s.maxGcFreedKB or -1), "às", tostring(s.maxAt),
    "pico heap KB", string.format("%.0f", s.maxHeapKB or -1), "listas", tostring(s.envLists),
    "heap KB", string.format("%.0f", collectgarbage("count")), "relógio", string.format("%.0f", os.clock()))
