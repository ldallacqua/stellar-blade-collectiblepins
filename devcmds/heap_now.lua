-- Read-only: the mod's live Lua heap now, after two full collections (~0.3 s freeze), and the
-- change since the previous run in KB/s. Run it twice, minutes apart, with the game idle: a
-- steady rise means something is retained per call (docs/ENGINE-AND-UE4SS-NOTES.md §11).
collectgarbage("collect"); collectgarbage("collect")
local kb = collectgarbage("count")
local prev = shared._heapProbe
shared._heapProbe = { kb = kb, t = os.clock() }
out("viva KB", string.format("%.0f", kb), prev and string.format("| desde a última: %+.0f KB em %.0f s (%.2f KB/s)",
    kb - prev.kb, os.clock() - prev.t, (kb - prev.kb) / (os.clock() - prev.t)) or "")
