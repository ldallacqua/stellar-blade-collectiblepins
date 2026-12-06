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
local GONE_RADIUS = 10 * 100    -- objeto que some com você a até 10 m: você pegou (latas somem)

local CAN_SCAN_EVERY = 1
local CAN_PICKUP_RADIUS = 5 * 100

local GS, cls, itemCls
local tracker
local log = function() end
local index = {}                -- alias -> { actor, last, ms, x, y, z }
local pending, pendingAt = nil, 1
local lastIndex = -math.huge
local world
local stats = { changes = 0, indexed = 0 }

local canWorlds, canActors, nextCanScan = {}, {}, -math.huge

function M.init(opts)
    tracker = opts.tracker
    log = opts.log or log
    GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
    for _, m in ipairs(opts.markers or {}) do
        if m.cat == "can" and not m.nier then canWorlds[m.world] = true end
    end
    if next(canWorlds) then itemCls = StaticFindObject("/Script/SB.SBItem") end
    return GS ~= nil and GS:IsValid() and cls ~= nil and cls:IsValid()
end

local function str(v)
    local ok, s = pcall(function() return v:ToString() end)
    return ok and s or nil
end

local function indexSome()
    local last = math.min(#pending, pendingAt + INDEX_PER_TICK - 1)
    for i = pendingAt, last do
        local a = pending[i]
        if a:IsValid() then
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
                -- Quando a máquina não está na coleta de posições, o ator carregado da lata
                -- fica junto dela e dá uma posição no mundo.
                if m.vending and not m.x and (pos.X ~= 0 or pos.Y ~= 0 or pos.Z ~= 0) then
                    m.x, m.y, m.z = pos.X, pos.Y, pos.Z
                end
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

local function canItemAlias(actor)
    local alias
    actor.Arguemnts:ForEach(function(_, param)
        local digits = param:get():ToString()
        if digits:match("^%d%d%d$") then alias = "Can_" .. digits end
    end)
    return alias
end

local function checkLooseCans(p, playerPos, now)
    if not (itemCls and itemCls:IsValid() and canWorlds[world]) then return end
    if now >= nextCanScan then
        nextCanScan = now + CAN_SCAN_EVERY
        canActors = {}
        local items = {}
        GS:GetAllActorsOfClass(p, itemCls, items)
        for _, param in ipairs(items) do
            local actor = param:get()
            if actor and actor:IsValid() and actor:GetClass():GetFName():ToString() == "BP_Item_Can_C" then
                local alias = canItemAlias(actor)
                if alias and not tracker.has(alias) then
                    local pos = actor:K2_GetActorLocation()
                    canActors[#canActors + 1] = { actor = actor, alias = alias, x = pos.X, y = pos.Y, z = pos.Z }
                end
            end
        end
    end

    -- O ator do marcador fica Off. A lata coletável se oculta com a interação ainda ativa
    -- por ~300 ms. Só sumir ou ficar oculta também pode ser streaming.
    for _, can in ipairs(canActors) do
        local dx, dy, dz = can.x - playerPos.X, can.y - playerPos.Y, can.z - playerPos.Z
        if dx * dx + dy * dy + dz * dz <= CAN_PICKUP_RADIUS * CAN_PICKUP_RADIUS and not tracker.has(can.alias) then
            local actor = can.actor
            if actor:IsValid() and actor.bHidden and actor.ShowInteractionRemainTime > 0
                and canItemAlias(actor) == can.alias then
                tracker.markLiveItem(can.alias)
            end
        end
    end
end

function M.reset()
    world = nil
    index, pending, lastIndex = {}, nil, -math.huge
    canActors, nextCanScan = {}, -math.huge
end

-- main.lua só chama depois que o mapa carrega e o contexto fica livre.
function M.tick(p, worldAlias)
    local now = os.clock()
    if worldAlias ~= world then
        M.reset()
        world = worldAlias
    end
    if not worldAlias then return end
    local pawn = p and p.Pawn
    if not (pawn and pawn:IsValid()) then return end

    if pending then
        indexSome()
    elseif now - lastIndex >= REINDEX_EVERY then
        lastIndex = now
        local actors = {}
        GS:GetAllActorsOfClass(p, cls, actors)
        pending, pendingAt = {}, 1
        -- O parâmetro remoto pertence à chamada de GetAllActorsOfClass. Guardamos só
        -- os atores para que o próximo tick não leia o parâmetro de uma chamada anterior.
        for _, v in ipairs(actors) do
            local ok, actor = pcall(function() return v:get() end)
            if not ok then actor = v end
            if actor then pending[#pending + 1] = actor end
        end
    end

    local l = pawn:K2_GetActorLocation()
    checkLooseCans(p, l, now)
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
