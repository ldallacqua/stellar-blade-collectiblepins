-- OutfitPins live: percebe na hora quando você pega ou abre um colecionável, lendo o estado atual
-- (StateTagName) dos objetos do mundo (SBZoneEnvActor) dos marcadores perto de você.
--
-- Por que assim: os ganchos nas funções de rede do jogo (ServerRequest_ZoneEnvChangeState,
-- ServerRequest_ItemBucketItemAdd, ClientBroadcast_*) nunca disparam, nem pegando um documento
-- (espião devcmds/spy_rpcs.lua, 2026-12-06). E o save no disco só muda quando o jogo grava.
--
-- Custo: GetAllActorsOfClass desta classe < 1 ms (~180 atores em Xion); o nome de cada ator é
-- lido aos poucos (INDEX_PER_TICK por vez), e a cada vez só se lê o estado dos que faltam a até
-- WATCH_RADIUS. Só leituras: nada de widgets aqui. Rodar no game thread (ExecuteInGameThread),
-- que também anda com o jogo pausado (lendo um documento, por exemplo).
local M = {}

local REINDEX_EVERY = 5         -- s: atores entram e saem com o streaming do mundo
local INDEX_PER_TICK = 30
local WATCH_RADIUS = 40 * 100   -- 40 m, em unidades do jogo
local START_AFTER = 8           -- s depois de entrar no mundo (o jogo ainda restaura estados)
local GONE_RADIUS = 10 * 100    -- objeto que some com você a até 10 m: você pegou (latas somem)

local GS, cls
local tracker
local log = function() end
local index = {}                -- alias -> { actor, last, ms, x, y, z }
local pending, pendingAt = nil, 1
local lastIndex = -math.huge
local world, enteredAt = nil, 0
local stats = { changes = 0, indexed = 0 }

function M.init(opts)
    tracker = opts.tracker
    log = opts.log or log
    GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
    return GS ~= nil and GS:IsValid() and cls ~= nil and cls:IsValid()
end

local function str(v)
    local ok, s = pcall(function() return v:ToString() end)
    return ok and s or nil
end

local function indexSome()
    local last = math.min(#pending, pendingAt + INDEX_PER_TICK - 1)
    for i = pendingAt, last do
        local v = pending[i]
        local okU, a = pcall(function() return v:get() end)
        if not okU then a = v end
        if a and a:IsValid() then
            local alias = str(a.EnvSpawnAlias)
            local ms = alias and tracker.markersFor(alias)
            if ms then
                local old = index[alias]
                local m = ms[1]
                -- Estado de referência: o que já tínhamos visto; senão o do save (o objeto pode ter
                -- sido carregado perto de você já aberto); senão o atual.
                local base = old and old.last
                if not base and tracker.envStateOf then base = tracker.envStateOf(m.id) end
                -- O marcador pode vir de coordenadas locais de outro nível. A distância da
                -- interação vem do ator no mundo (a caixa 048 ficava 320 m fora do alcance).
                local pos = a:K2_GetActorLocation()
                index[alias] = {
                    actor = a, ms = ms, x = pos.X, y = pos.Y, z = pos.Z,
                    last = base or str(a.StateTagName),
                }
            end
        end
    end
    pendingAt = last + 1
    if pendingAt > #pending then
        pending = nil
        local n = 0
        for _ in pairs(index) do n = n + 1 end
        if n ~= stats.indexed then log("ao vivo: %d marcadores com objeto carregado", n) end
        stats.indexed = n
    end
end

local function anyOpen(ms)
    for i = 1, #ms do if not tracker.isDone(ms[i]) then return true end end
    return false
end

-- worldAlias: mundo atual (nil fora de um mundo com marcadores); p: PlayerController.
function M.tick(p, worldAlias)
    local now = os.clock()
    if worldAlias ~= world then
        world, enteredAt = worldAlias, now
        index, pending, lastIndex = {}, nil, -math.huge
        return
    end
    if not worldAlias or now - enteredAt < START_AFTER then return end
    local pawn = p and p.Pawn
    if not (pawn and pawn:IsValid()) then return end

    if pending then
        indexSome()
    elseif now - lastIndex >= REINDEX_EVERY then
        lastIndex = now
        local acts = {}
        GS:GetAllActorsOfClass(p, cls, acts)
        pending, pendingAt = acts, 1
    end

    local l = pawn:K2_GetActorLocation()
    local r2 = WATCH_RADIUS * WATCH_RADIUS
    for alias, e in pairs(index) do
        if e.x then
            local dx, dy, dz = e.x - l.X, e.y - l.Y, e.z - l.Z
            local d2 = dx * dx + dy * dy + dz * dz
            if d2 <= r2 and anyOpen(e.ms) and e.actor then
                if e.actor:IsValid() then
                    local st = str(e.actor.StateTagName)
                    if st and st ~= e.last then
                        stats.changes = stats.changes + 1
                        tracker.liveChange(alias, e.last or "?", st, math.sqrt(d2) / 100)
                        e.last = st
                    end
                else
                    -- Sumiu. Perto de você: foi pego (a lata some do mundo). Longe: saiu do streaming;
                    -- fica o último estado, para comparar quando o objeto voltar.
                    e.actor = nil
                    if d2 <= GONE_RADIUS * GONE_RADIUS then
                        stats.changes = stats.changes + 1
                        tracker.liveChange(alias, e.last or "?", "Sumiu", math.sqrt(d2) / 100)
                    end
                end
            end
        end
    end
end

function M.stats() return stats end

return M
