-- CollectiblePins live: percebe na hora quando você pega ou abre um colecionável, lendo o estado atual
-- (StateTagName) dos objetos do mundo (SBZoneEnvActor) dos marcadores perto de você.
--
-- Por que assim: os ganchos nas funções de rede do jogo (ServerRequest_ZoneEnvChangeState,
-- ServerRequest_ItemBucketItemAdd, ClientBroadcast_*) nunca disparam, nem pegando um documento
-- (espião devcmds/spy_rpcs.lua, 2026-12-06). E o save no disco só muda quando o jogo grava.
--
-- Custo: GetAllActorsOfClass desta classe < 1 ms (~180 atores em Xion); o nome de cada ator é
-- lido aos poucos (INDEX_PER_PASS por vez), e a cada vez só se lê o estado dos que faltam a até
-- WATCH_RADIUS. Só leituras: nada de widgets aqui. Rodar no game thread (ExecuteInGameThread),
-- que também anda com o jogo pausado (lendo um documento, por exemplo).
--
-- Nenhum objeto do jogo é guardado de um tick para outro. No mundo aberto (Terras Áridas) o
-- streaming descarrega atores e a coleta de lixo libera a memória deles, e até IsValid() num
-- objeto já liberado derruba o UE4SS (crash de 2026-12-06 voltando a pé para Xion:
-- UObject::IsUnreachable dentro de um IsValid() deste laço). Entre ticks fica só o endereço
-- (um número). Para ler, cada passada pede de novo a lista de atores vivos (aliveActors) e usa
-- o objeto dessa lista. O mesmo endereço pode ser reaproveitado por outro ator depois da
-- coleta, então quem lê estado confere o nome antes.
--
-- A tabela de saída de cada GetAllActorsOfClass fica presa para sempre no UE4SS v3.0.1, com
-- tudo o que ele pôs nela: uma tabela nova por busca retinha ~85 KB (308 atores em Terras
-- Áridas), e a memória do Lua do mod chegou a 336 MB, com coletas de lixo de 113 ms no meio de
-- uma passada (medido em 2026-12-06, devcmds/test_outparam_leak.lua). Por isso cada classe usa
-- sempre a mesma tabela, esvaziada antes da busca: sobram ~2 KB retidos por chamada.
local M = {}

local REINDEX_EVERY = 5         -- s: atores entram e saem com o streaming do mundo
-- s entre passadas nos objetos dos marcadores (índice e estados). Cada passada pede a lista de
-- atores de novo: ~0,3 ms a chamada e ~4 µs por ator para tirar o objeto da lista (308 atores
-- em Terras Áridas: ~1,7 ms, medido em 2026-12-06). Os estados que interessam (lido, aberto,
-- sumiu) ficam, então meio segundo de atraso não perde nada; a janela curta das latas tem a
-- própria checagem a cada tick.
local ENV_EVERY = 0.5
-- Objetos lidos por passada. Cada passada paga a lista inteira (~1,5 ms com 308 atores) e cada
-- objeto lido custa ~15 µs: com 30, o reindex completo de Terras Áridas levava 11 passadas (~33
-- ms a cada minuto); com 80, 4 passadas de ~3 ms (medido em 2026-12-06, docs/PERFORMANCE.md).
local INDEX_PER_PASS = 80
-- O reindex só lê os endereços que não estavam na lista anterior: reler os 308 atores de Terras
-- Áridas, 30 por passada, mantinha uma lista nova a cada passada o tempo todo, e cada lista deixa
-- ~85 KB de lixo (uma coleta completa a cada ~12 s, com picos de ~10 ms na passada). Um endereço
-- pode ser reaproveitado por outro ator entre duas listas, então a cada FULL_REINDEX_EVERY todos
-- são lidos de novo.
local FULL_REINDEX_EVERY = 60
-- Pegar, ler ou abrir pede chegar a poucos metros do objeto. Com 40 m, ficar perto de um
-- marcador que ainda não dá para pegar pedia a lista inteira de atores duas vezes por segundo.
local WATCH_RADIUS = 20 * 100   -- 20 m, em unidades do jogo
local GONE_RADIUS = 10 * 100    -- objeto que some com você a até 10 m: você pegou (latas somem)

-- Latas soltas: a lista de itens (com a classe de cada ator) é pedida de novo quando você andou
-- CAN_RESCAN_MOVE desde a última busca, ou a cada CAN_RESCAN_EVERY. As latas não andam; só o
-- streaming do mundo muda o que está carregado, e ele acompanha você.
local CAN_SCAN_EVERY = 2
local CAN_RESCAN_EVERY = 10
local CAN_RESCAN_MOVE = 25 * 100
local CAN_PICKUP_RADIUS = 5 * 100

local GS, cls, itemCls
local tracker
local log = function() end
local index = {}                -- alias -> { addr, last, ms, x, y, z }
local known, lastFull = {}, -math.huge -- endereço -> true: lido no reindex e ainda na lista
local pending, pendingAt = nil, 1 -- endereços a indexar, da última lista completa
local lastIndex, lastEnv = -math.huge, -math.huge
local world
local stats = { changes = 0, indexed = 0, actors = 0, envLists = 0, passMs = 0, maxPassMs = 0, maxGcFreedKB = 0, maxAt = "", maxHeapKB = 0 }

local canWorlds, canActors, nextCanScan = {}, {}, -math.huge -- canActors: { addr, alias, x, y, z }
local lastCanScan, canScanX, canScanY = -math.huge, nil, nil
local perf = { mark = function() end }
-- Posição de um ator (main.lua passa uma que lê propriedades em vez de chamar a função do jogo).
local location = function(a) local l = a:K2_GetActorLocation(); return l.X, l.Y, l.Z end
local ppos = { X = 0, Y = 0, Z = 0 } -- posição da personagem nesta chamada (reaproveitada)

function M.init(opts)
    tracker = opts.tracker
    log = opts.log or log
    if opts.perf then perf = opts.perf end
    if opts.location then location = opts.location end
    GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
    for _, m in ipairs(opts.markers or {}) do
        if m.cat == "can" and not m.nier then canWorlds[m.world] = true end
    end
    if next(canWorlds) then itemCls = StaticFindObject("/Script/SB.SBItem") end
    return GS ~= nil and GS:IsValid() and cls ~= nil and cls:IsValid()
end

local function toStr(v) return v:ToString() end
local function str(v) -- função fixa no pcall: lida para cada ator indexado e cada vizinho
    local ok, s = pcall(toStr, v)
    return ok and s or nil
end

-- Tabelas de saída das buscas, uma por classe, reaproveitadas (veja o topo). Entre uma busca e
-- outra elas ainda seguram os embrulhos da busca anterior, mas ninguém lê nada delas.
local envOut, itemOut = {}, {}
-- Mapas endereço -> ator, um por classe, esvaziados a cada busca em vez de recriados.
local envAlive, itemAlive = {}, {}

local function getFirst(list) return list[1]:get() end

-- Atores da classe vivos nesta chamada: endereço -> objeto. Os objetos só valem até o fim da
-- chamada atual ao game thread; nunca guarde um deles.
local function aliveActors(p, class, list, alive)
    local n = 0
    for k in pairs(alive) do alive[k] = nil end
    for i = #list, 1, -1 do list[i] = nil end
    GS:GetAllActorsOfClass(p, class, list)
    if #list == 0 then return alive, 0 end
    -- Os itens da lista de saída vêm embrulhados (RemoteUnrealParam): o ator sai com :get().
    local wrapped = pcall(getFirst, list)
    for i = 1, #list do
        local a = list[i]
        if wrapped then a = a:get() end
        local addr = a and a:GetAddress()
        if addr and addr ~= 0 then alive[addr] = a; n = n + 1 end
    end
    return alive, n
end

local function indexSome(alive)
    local last = math.min(#pending, pendingAt + INDEX_PER_PASS - 1)
    for i = pendingAt, last do
        local addr = pending[i]
        local a = alive[addr] -- nil: saiu do streaming desde a lista completa
        if a then
            known[addr] = true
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
                local px, py, pz = location(a)
                -- Quando a máquina não está na coleta de posições, o ator carregado da lata
                -- fica junto dela e dá uma posição no mundo.
                if m.vending and not m.x and (px ~= 0 or py ~= 0 or pz ~= 0) then
                    m.x, m.y, m.z = px, py, pz
                    if tracker.touch then tracker.touch() end
                end
                index[alias] = {
                    addr = addr, ms = ms, x = px, y = py, z = pz,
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
        if n ~= stats.indexed then
            log("ao vivo: %d marcadores com objeto carregado (%d objetos no mundo; passada %.1f ms, máx. %.1f ms)",
                n, stats.actors, stats.passMs, stats.maxPassMs)
        end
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
    if not (itemCls and canWorlds[world]) then return end
    local alive -- lista nova de itens, pedida no máximo uma vez nesta chamada
    local moved = not canScanX
    if not moved then
        local dx, dy = playerPos.X - canScanX, playerPos.Y - canScanY
        moved = dx * dx + dy * dy >= CAN_RESCAN_MOVE * CAN_RESCAN_MOVE
    end
    if now >= nextCanScan and (moved or now - lastCanScan >= CAN_RESCAN_EVERY) then
        local t0 = os.clock()
        nextCanScan, lastCanScan = now + CAN_SCAN_EVERY, now
        canScanX, canScanY = playerPos.X, playerPos.Y
        canActors = {}
        alive = aliveActors(p, itemCls, itemOut, itemAlive)
        for addr, actor in pairs(alive) do
            if actor:GetClass():GetFName():ToString() == "BP_Item_Can_C" then
                local alias = canItemAlias(actor)
                if alias and not tracker.has(alias) then
                    local cx, cy, cz = location(actor)
                    canActors[#canActors + 1] = { addr = addr, alias = alias, x = cx, y = cy, z = cz }
                end
            end
        end
        perf.mark("live:latas", os.clock() - t0)
    end

    -- O ator do marcador fica Off. A lata coletável se oculta com a interação ainda ativa
    -- por ~300 ms. Só sumir ou ficar oculta também pode ser streaming. Perto de uma lata, a
    -- lista de itens é pedida de novo a cada tick (10 vezes por segundo) para pegar essa janela.
    for _, can in ipairs(canActors) do
        local dx, dy, dz = can.x - playerPos.X, can.y - playerPos.Y, can.z - playerPos.Z
        if dx * dx + dy * dy + dz * dz <= CAN_PICKUP_RADIUS * CAN_PICKUP_RADIUS and not tracker.has(can.alias) then
            alive = alive or aliveActors(p, itemCls, itemOut, itemAlive)
            local actor = alive[can.addr]
            -- O nome do item confere que o endereço ainda é a mesma lata.
            if actor and actor.bHidden and actor.ShowInteractionRemainTime > 0
                and canItemAlias(actor) == can.alias then
                tracker.markLiveItem(can.alias)
            end
        end
    end
end

-- Algum marcador que falta, com objeto conhecido, a até WATCH_RADIUS de você? (só Lua)
local function anyNear(l)
    local r2 = WATCH_RADIUS * WATCH_RADIUS
    for _, e in pairs(index) do
        if e.x and e.addr then
            local dx, dy, dz = e.x - l.X, e.y - l.Y, e.z - l.Z
            if dx * dx + dy * dy + dz * dz <= r2 and anyOpen(e.ms) then return true end
        end
    end
    return false
end

-- Estado dos objetos dos marcadores que faltam a até WATCH_RADIUS de você.
local function watchNear(alive, l)
    local r2 = WATCH_RADIUS * WATCH_RADIUS
    for alias, e in pairs(index) do
        if e.x and e.addr then
            local dx, dy, dz = e.x - l.X, e.y - l.Y, e.z - l.Z
            local d2 = dx * dx + dy * dy + dz * dz
            if d2 <= r2 and anyOpen(e.ms) then
                local a = alive[e.addr]
                -- Endereço reaproveitado por outro ator depois da coleta: o nosso não existe mais.
                if a and str(a.EnvSpawnAlias) ~= alias then a = nil end
                if a then
                    local st = str(a.StateTagName)
                    if st and st ~= e.last then
                        stats.changes = stats.changes + 1
                        tracker.liveChange(alias, e.last or "?", st, math.sqrt(d2) / 100)
                        e.last = st
                    end
                else
                    -- Sumiu. Perto de você: foi pego (a lata some do mundo). Longe: saiu do
                    -- streaming; fica o último estado, para comparar quando o objeto voltar.
                    -- Se outro ator está no endereço, o próximo reindex lê quem é.
                    known[e.addr] = nil
                    e.addr = nil
                    if d2 <= GONE_RADIUS * GONE_RADIUS then
                        stats.changes = stats.changes + 1
                        tracker.liveChange(alias, e.last or "?", "Sumiu", math.sqrt(d2) / 100)
                    end
                end
            end
        end
    end
end

function M.reset()
    world = nil
    index, pending, lastIndex, lastEnv = {}, nil, -math.huge, -math.huge
    known, lastFull = {}, -math.huge
    canActors, nextCanScan = {}, -math.huge
    lastCanScan, canScanX, canScanY = -math.huge, nil, nil
    for k in pairs(envAlive) do envAlive[k] = nil end
    for k in pairs(itemAlive) do itemAlive[k] = nil end
end

-- Há algo a fazer agora? Só Lua, para main.lua nem pedir o controle ao jogo quando não há.
-- A passada nos objetos vem a cada ENV_EVERY (e com ela a busca de latas, que tem os próprios
-- prazos); entre elas, só uma lata conhecida a menos de CAN_PICKUP_RADIUS pede a passada rápida.
-- pl: posição da personagem lida pela bússola ({ x, y, z, at }), ou nil.
local FRESH = 0.25
function M.due(now, pl)
    if now - lastEnv >= ENV_EVERY then return true end
    if #canActors == 0 then return false end
    if not (pl and pl.x and now - pl.at <= FRESH) then return true end
    local r2 = CAN_PICKUP_RADIUS * CAN_PICKUP_RADIUS
    for i = 1, #canActors do
        local c = canActors[i]
        local dx, dy, dz = c.x - pl.x, c.y - pl.y, c.z - pl.z
        if dx * dx + dy * dy + dz * dz <= r2 then return true end
    end
    return false
end

-- Solta os atores das buscas desta chamada. Guardados até a próxima busca (segundos), eles
-- sobreviviam às coletas pequenas do coletor geracional e só saíam numa coleta completa, de
-- ~6 MB de uma vez (engasgo de ~7 ms, medido em 2026-12-06).
local function releaseLists()
    for k in pairs(envAlive) do envAlive[k] = nil end
    for k in pairs(itemAlive) do itemAlive[k] = nil end
    for i = #envOut, 1, -1 do envOut[i] = nil end
    for i = #itemOut, 1, -1 do itemOut[i] = nil end
end

-- main.lua só chama depois que o mapa carrega e o contexto fica livre.
local function tick(p, worldAlias)
    local now = os.clock()
    if worldAlias ~= world then
        M.reset()
        world = worldAlias
    end
    if not worldAlias then return end
    local pawn = p and p.Pawn
    if not (pawn and pawn:IsValid()) then return end

    local l = ppos
    l.X, l.Y, l.Z = location(pawn)
    checkLooseCans(p, l, now)
    if now - lastEnv < ENV_EVERY then return end
    lastEnv = now
    -- Sem índice para fazer e sem marcador aberto por perto, nem pede a lista.
    local reindexDue = not pending and now - lastIndex >= REINDEX_EVERY
    if not (pending or reindexDue or anyNear(l)) then return end

    local t0, kb0 = os.clock(), collectgarbage("count") or 0
    if kb0 > stats.maxHeapKB then stats.maxHeapKB = kb0 end
    local alive, n = aliveActors(p, cls, envOut, envAlive)
    stats.actors, stats.envLists = n, stats.envLists + 1
    if not pending and now - lastIndex >= REINDEX_EVERY then
        lastIndex = now
        if now - lastFull >= FULL_REINDEX_EVERY then lastFull, known = now, {} end
        local still = {}
        pending, pendingAt = {}, 1
        for addr in pairs(alive) do
            if known[addr] then still[addr] = true else pending[#pending + 1] = addr end
        end
        known = still
        -- Objeto que saiu do streaming longe de você: esquece o endereço sem contar como pego
        -- (os de perto ficam com watchNear, que decide se você pegou).
        local r2 = WATCH_RADIUS * WATCH_RADIUS
        for _, e in pairs(index) do
            if e.addr and not alive[e.addr] and e.x then
                local dx, dy, dz = e.x - l.X, e.y - l.Y, e.z - l.Z
                if dx * dx + dy * dy + dz * dz > r2 then e.addr = nil end
            end
        end
    end
    if pending then indexSome(alive) end
    watchNear(alive, l)
    perf.mark("live:objetos", os.clock() - t0)
    stats.passMs = (os.clock() - t0) * 1000
    if stats.passMs > stats.maxPassMs then
        -- Memória do Lua que caiu durante a passada: o coletor de lixo rodou dentro dela.
        stats.maxPassMs, stats.maxGcFreedKB, stats.maxAt = stats.passMs, kb0 - (collectgarbage("count") or kb0), os.date("%H:%M:%S")
    end
end

function M.tick(p, worldAlias)
    local ok, err = pcall(tick, p, worldAlias)
    releaseLists()
    if not ok then error(err, 0) end
end

function M.stats() return stats end

return M
