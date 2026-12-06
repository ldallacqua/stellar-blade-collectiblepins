-- Measures how much Lua memory UE4SS keeps after a UFunction call with an array out-param.
-- Read-only (no widget, no hook). Freezes the game for ~1 s: two double full collections per
-- variant. Run in a stable world.
-- 2026-12-06, Terras Áridas, UE4SS v3.0.1, 308 SBZoneEnvActor:
--   new out table each call     85.05 KB kept per call (the table and every wrapper in it)
--   same table, emptied first    2.13 KB kept per call
--   struct in-param (VSize)      0 KB
-- So every call site keeps one out table and empties it before each call (live.lua, mappins.lua,
-- ui.lua). The remaining ~2 KB per call is why live.lua calls GetAllActorsOfClass only when it
-- has something to read.
local p = getPc()
if not p then out("no PlayerController"); return end
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local KML = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
local function full() collectgarbage("collect"); collectgarbage("collect"); return collectgarbage("count") end
local reuse, n = {}, 0
local variants = {
    { "new out table", 30, function() local l = {}; GS:GetAllActorsOfClass(p, cls, l); n = #l end },
    { "same table, emptied", 30, function() for i = #reuse, 1, -1 do reuse[i] = nil end; GS:GetAllActorsOfClass(p, cls, reuse) end },
    { "struct in-param (VSize)", 1000, function() local _ = KML:VSize({ X = 1, Y = 2, Z = 3 }) end },
}
local res = {}
local base = full()
for _, v in ipairs(variants) do
    for _ = 1, v[2] do v[3]() end
    local now = full()
    res[#res + 1] = string.format("%s: %.2f KB kept per call", v[1], (now - base) / v[2])
    base = now
end
out(string.format("actors %d | %s | Lua memory %.0f KB", n, table.concat(res, " | "), base))
