-- Measures the resolution and the cost of the clocks Lua has inside UE4SS, to decide how to time
-- frames and the mod's own work. Pure Lua plus one UFunction call; touches no widget.
-- Usage: copy to out/cmd.lua (dev channel).
local function step(f)
    local a = f()
    local b = f()
    local n = 0
    while b == a and n < 1e7 do b = f(); n = n + 1 end
    return b - a, n
end
local d, n = step(os.clock)
out(string.format("os.clock step %.6f ms after %d calls", d * 1000, n))
local t0 = os.clock()
for _ = 1, 1e6 do local _ = os.clock() end
out(string.format("os.clock cost %.1f ns per call", (os.clock() - t0) * 1e3))

-- GameplayStatics:GetRealTimeSeconds goes through a UFunction call: cost of one call from Lua.
local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local pc = FindFirstOf("PlayerController")
if gs and pc and pc:IsValid() then
    local r1 = gs:GetRealTimeSeconds(pc)
    t0 = os.clock()
    for _ = 1, 1000 do local _ = gs:GetRealTimeSeconds(pc) end
    local per = (os.clock() - t0) * 1e6 / 1000
    out(string.format("GetRealTimeSeconds = %.4f; %.1f us per call from Lua", r1, per))
    t0 = os.clock()
    for _ = 1, 1000 do local _ = gs:GetWorldDeltaSeconds(pc) end
    per = (os.clock() - t0) * 1e6 / 1000
    out(string.format("GetWorldDeltaSeconds = %.5f; %.1f us per call from Lua", gs:GetWorldDeltaSeconds(pc), per))
end
local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
if ksl then out("frame count", ksl:GetFrameCount()) end
