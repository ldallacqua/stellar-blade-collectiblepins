-- Light in-game status (no object-array scans): world, zone, remaining markers and how far.
local p = getPc()
local pawn = p and p.Pawn
local loc = pawn and pawn:IsValid() and pawn:K2_GetActorLocation()
local zone = "?"
pcall(function() zone = pawn.CurrentZoneVolume.ZoneAlias:ToString() end)
out("world", tostring(current.worldAlias), "zone", zone, loc and string.format("player %.0f %.0f %.0f", loc.X, loc.Y, loc.Z) or "")
for _, m in ipairs(shared.currentMarkers() or {}) do
    local d = (loc and m.x) and math.sqrt((m.x - loc.X) ^ 2 + (m.y - loc.Y) ^ 2 + (m.z - loc.Z) ^ 2) / 100 or -1
    local st = shared.isDone(m) and "FEITO" or (shared.isBlocked(m) and "indisponivel" or "falta")
    out(m.id, st, string.format("%.0f m", d), m.fromSave and "pos-do-save" or "pos-da-tabela", shared.name(m))
end
