-- In-game status: is the overlay hook firing, which world, which markers remain and how far.
out("draws", tostring(_G.COLLECTIBLEPINS_DRAWS))
local hud = FindFirstOf("HUD")
out("hud", hud and hud:IsValid() and (hud:GetFullName() .. " bShowHUD=" .. tostring(hud.bShowHUD)) or "nil")
out("world", tostring(current.worldPath), tostring(current.worldAlias))
local pc = FindFirstOf("PlayerController")
local pawn = pc and pc:IsValid() and pc.Pawn
local p = pawn and pawn:IsValid() and pawn:K2_GetActorLocation()
if p then out("player", string.format("%.0f %.0f %.0f", p.X, p.Y, p.Z)) end
local list = shared.currentMarkers() or {}
for _, m in ipairs(list) do
    local d = (p and m.x) and math.sqrt((m.x - p.X) ^ 2 + (m.y - p.Y) ^ 2 + (m.z - p.Z) ^ 2) / 100 or -1
    out(m.id, shared.isDone(m) and "FEITO" or "falta", string.format("%.0f m", d), m.live and "conferida" or "", shared.name(m))
end
