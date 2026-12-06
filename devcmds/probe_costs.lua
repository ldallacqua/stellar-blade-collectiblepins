-- Measures what each kind of game access costs from Lua (time and Lua garbage per call), to decide
-- where the compass and the live reader spend their budget. Reads only: no widget is touched (this
-- runs from ExecuteInGameThread, not from a Blueprint Tick). Freezes the game for about a second.
-- Usage: copy to out/cmd.lua (dev channel). Results in out/cmd_result.txt.
local N = 1000
local function measure(name, f, n)
    n = n or N
    f() -- warm up (first property lookup, caches)
    collectgarbage("collect")
    collectgarbage("stop")
    local kb0 = collectgarbage("count")
    local t0 = os.clock()
    for _ = 1, n do f() end
    local dt = os.clock() - t0
    local kb1 = collectgarbage("count")
    collectgarbage("restart")
    out(string.format("%-34s %8.2f us  %7.0f B/call", name, dt * 1e6 / n, (kb1 - kb0) * 1024 / n))
end

local p = getPc()
if not p then out("no PlayerController"); return end
local pawn = p.Pawn
local cm = p.PlayerCameraManager
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
local engine = FindFirstOf("Engine")
local vp = engine and engine.GameViewport

out("-- baseline")
measure("empty function", function() end)
measure("pcall(closure)", function() pcall(function() end) end)
local function nop() end
measure("pcall(static fn)", function() pcall(nop) end)
measure("small table {a,b}", function() local _ = { 1, 2 } end)
measure("string.format %d m", function() local _ = string.format("%d m", 123) end)
measure("os.clock", function() local _ = os.clock() end)

out("-- objects")
measure("p.Pawn (object property)", function() local _ = p.Pawn end)
measure("pawn:IsValid()", function() local _ = pawn:IsValid() end)
measure("pawn:GetAddress()", function() local _ = pawn:GetAddress() end)
measure("p.PlayerCameraManager", function() local _ = p.PlayerCameraManager end)
measure("pawn.Controller", function() local _ = pawn.Controller end)
if engine then measure("engine.GameViewport", function() local _ = engine.GameViewport end) end
if vp then measure("viewport.World", function() local _ = vp.World end) end

out("-- UFunctions")
measure("pawn:K2_GetActorLocation()", function() local _ = pawn:K2_GetActorLocation() end)
measure("  + read .X .Y .Z", function() local l = pawn:K2_GetActorLocation(); local _ = l.X + l.Y + l.Z end)
measure("p:GetControlRotation()", function() local _ = p:GetControlRotation() end)
if cm and cm:IsValid() then
    measure("cm:GetCameraRotation()", function() local _ = cm:GetCameraRotation() end)
    measure("cm:GetCameraLocation()", function() local _ = cm:GetCameraLocation() end)
    measure("  rotation .Yaw", function() local _ = cm:GetCameraRotation().Yaw end)
    local okC = pcall(function() return cm.CameraCachePrivate.POV.Rotation.Yaw end)
    if okC then
        measure("cm.CameraCachePrivate.POV.Rotation.Yaw", function() local _ = cm.CameraCachePrivate.POV.Rotation.Yaw end)
        measure("POV once, then Location+Rotation", function()
            local pov = cm.CameraCachePrivate.POV
            local l, r = pov.Location, pov.Rotation
            local _ = l.X + l.Y + r.Yaw
        end)
    else
        out("CameraCachePrivate not readable")
    end
end
if vp then measure("GS:GetPlayerController(vp, 0)", function() local _ = GS:GetPlayerController(vp, 0) end) end
measure("GS:GetPlayerCameraManager(p, 0)", function() local _ = GS:GetPlayerCameraManager(p, 0) end)
measure("ktl:Conv_StringToText", function() local _ = ktl:Conv_StringToText("Faltam aqui: 12") end)

out("-- Lua side of the compass")
local list = shared.currentMarkers() or {}
measure(string.format("isDone+isBlocked x%d markers", #list), function()
    for i = 1, #list do
        local m = list[i]
        if not shared.isDone(m) then local _ = shared.isBlocked(m) end
    end
end, 100)
measure(string.format("distance x%d markers", #list), function()
    local x, y, z = 0, 0, 0
    for i = 1, #list do
        local m = list[i]
        if m.x then local dx, dy, dz = m.x - x, m.y - y, m.z - z; local _ = dx * dx + dy * dy + dz * dz end
    end
end, 100)

out("-- actor lists")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
local outT = {}
if cls and cls:IsValid() then
    measure("GetAllActorsOfClass(env), reused table", function()
        for i = #outT, 1, -1 do outT[i] = nil end
        GS:GetAllActorsOfClass(p, cls, outT)
    end, 50)
    out("  actors: " .. #outT)
    measure("  + :get() and GetAddress for each", function()
        for i = #outT, 1, -1 do outT[i] = nil end
        GS:GetAllActorsOfClass(p, cls, outT)
        for i = 1, #outT do local a = outT[i]:get(); local _ = a:GetAddress() end
    end, 50)
end

out("-- garbage collector")
local kb = collectgarbage("count")
local t0 = os.clock()
collectgarbage("collect")
out(string.format("full collect: %.1f ms, heap %.0f KB -> %.0f KB", (os.clock() - t0) * 1000, kb, collectgarbage("count")))
