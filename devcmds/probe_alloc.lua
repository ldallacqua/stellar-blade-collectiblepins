-- Read-only: how much Lua memory one GetAllActorsOfClass(SBZoneEnvActor) call allocates with a
-- reused out table, and how much unwrapping each item with :get() (and GetAddress) adds. The GC is
-- stopped only between the readings. Measured 2026-12-06 in Terras Áridas, 308 actors: list 77 KB,
-- :get() 72 KB, address map 12 KB (docs/ENGINE-AND-UE4SS-NOTES.md §11).
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
local p = getPc()
local t = shared._allocProbeOut or {}
shared._allocProbeOut = t
local function empty() for i = #t, 1, -1 do t[i] = nil end end
empty(); GS:GetAllActorsOfClass(p, cls, t) -- primeira: enche a tabela
collectgarbage("collect")
collectgarbage("stop")
local k0 = collectgarbage("count")
empty(); GS:GetAllActorsOfClass(p, cls, t)
local k1 = collectgarbage("count")
local n = #t
for i = 1, n do local a = t[i]:get() end
local k2 = collectgarbage("count")
for i = 1, n do local a = t[i]:get(); local x = a:GetAddress() end
local k3 = collectgarbage("count")
local alive = {}
for i = 1, n do local a = t[i]:get(); alive[a:GetAddress()] = a end
local k4 = collectgarbage("count")
collectgarbage("restart")
out(string.format("atores %d | lista %.1f KB | :get() %.1f KB | :get()+GetAddress %.1f KB | mapa alive %.1f KB",
    n, k1 - k0, k2 - k1, k3 - k2, k4 - k3))
