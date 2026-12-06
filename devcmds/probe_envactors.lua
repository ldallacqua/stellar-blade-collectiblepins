-- Measures GetAllActorsOfClass(SBZoneEnvActor) and reads EnvSpawnAlias / StateTagName of the
-- actors that are markers in the current world. Read-only. Writes out\\envactors.txt.
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
local p = getPc()
if not (cls and cls:IsValid() and p) then out("sem classe ou PC") return end
local t0 = os.clock()
local acts = {}
GS:GetAllActorsOfClass(p, cls, acts)
local t1 = os.clock()
local want = {}
for _, m in ipairs(shared.currentMarkers() or {}) do
    want[m.id] = m
    for _, n in ipairs(m.names or {}) do want[n] = m end
end
local lines, found = {}, 0
local pawn = p.Pawn
local pl = pawn and pawn:IsValid() and pawn:K2_GetActorLocation()
for _, v in ipairs(acts) do
    local a = v:get()
    if a and a:IsValid() then
        local alias = a.EnvSpawnAlias:ToString()
        local m = want[alias]
        if m then
            found = found + 1
            local st = a.StateTagName:ToString()
            local d = -1
            if pl then local l = a:K2_GetActorLocation(); d = math.sqrt((l.X - pl.X) ^ 2 + (l.Y - pl.Y) ^ 2 + (l.Z - pl.Z) ^ 2) / 100 end
            lines[#lines + 1] = string.format("%s\t%s\t%s\t%.0f m\tdone=%s", alias, m.cat or "?", st, d, tostring(tracker.isDone(m)))
        end
    end
end
local t2 = os.clock()
table.sort(lines)
writeFile("envactors.txt", table.concat(lines, "\n") .. "\n")
out(string.format("%d atores, GetAllActorsOfClass %.1f ms, leitura %.1f ms, %d são marcadores (de %d no mundo)", #acts, (t1 - t0) * 1000, (t2 - t1) * 1000, found, #(shared.currentMarkers() or {})))
