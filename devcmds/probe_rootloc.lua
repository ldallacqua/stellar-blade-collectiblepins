-- Checks that an actor's position can be read from its root component's RelativeLocation (a
-- property read, a few µs) instead of K2_GetActorLocation (a UFunction call: 514 µs on the player
-- character, devcmds/probe_costs.lua). Valid when the root component has no AttachParent.
-- Compares both on the player and on the world objects the live reader indexes, and times them.
-- Reads only. Usage: copy to out/cmd.lua (dev channel).
local function rootLoc(a)
    local root = a.RootComponent
    if not (root and root:IsValid()) then return nil, "no root" end
    local parent = root.AttachParent
    if parent and parent:IsValid() then return nil, "attached to " .. parent:GetFName():ToString() end
    local l = root.RelativeLocation
    return l.X, l.Y, l.Z
end
local function diff(a)
    local x, y, z = rootLoc(a)
    if not x then return nil, y end
    local l = a:K2_GetActorLocation()
    return math.max(math.abs(x - l.X), math.abs(y - l.Y), math.abs(z - l.Z))
end
local function time(name, f, n)
    local t0 = os.clock()
    for _ = 1, n do f() end
    out(string.format("%-36s %8.2f us", name, (os.clock() - t0) * 1e6 / n))
end

local p = getPc()
local pawn = p and p.Pawn
if not (pawn and pawn:IsValid()) then out("no pawn"); return end
local root = pawn.RootComponent
out("pawn root:", root and root:GetFName():ToString(), "AttachParent:", tostring(root and root.AttachParent))
out("pawn diff:", diff(pawn))
time("rootLoc(pawn)", function() rootLoc(pawn) end, 500)
time("pawn:K2_GetActorLocation()", function() pawn:K2_GetActorLocation() end, 100)
time("pawn.RootComponent:K2_GetComponentLocation()", function() pawn.RootComponent:K2_GetComponentLocation() end, 200)
local cm = p.PlayerCameraManager
time("cm.CameraCachePrivate.POV (Loc+Rot)", function()
    local pov = cm.CameraCachePrivate.POV
    local l, r = pov.Location, pov.Rotation
    return l.X + r.Yaw
end, 500)
local pov = cm.CameraCachePrivate.POV
local r1, r2 = pov.Rotation.Yaw, cm:GetCameraRotation().Yaw
local l1, l2 = pov.Location, cm:GetCameraLocation()
out(string.format("camera yaw cache %.3f vs UFunction %.3f; location diff %.2f", r1, r2,
    math.max(math.abs(l1.X - l2.X), math.abs(l1.Y - l2.Y), math.abs(l1.Z - l2.Z))))

local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
local list = {}
GS:GetAllActorsOfClass(p, cls, list)
local n, attached, maxd, noroot = 0, 0, 0, 0
local first
for i = 1, #list do
    local a = list[i]:get()
    local d, why = diff(a)
    n = n + 1
    if d then if d > maxd then maxd = d end
    elseif why == "no root" then noroot = noroot + 1
    else attached = attached + 1; first = first or (a:GetFName():ToString() .. " " .. why) end
end
out(string.format("env actors %d: max diff %.2f, attached %d, no root %d%s", n, maxd, attached, noroot,
    first and (" (first: " .. first .. ")") or ""))
local a1 = list[1] and list[1]:get()
if a1 then
    time("rootLoc(env actor)", function() rootLoc(a1) end, 500)
    time("envActor:K2_GetActorLocation()", function() a1:K2_GetActorLocation() end, 100)
end
for i = #list, 1, -1 do list[i] = nil end
