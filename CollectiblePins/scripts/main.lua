-- CollectiblePins: mostra os colecionáveis que você ainda não pegou no mapa atual (roupas, latas,
-- pen drives, documentos, senhas, exospines, equipamentos, núcleos, módulos, caixas e baús):
-- uma bússola no topo da tela, com direção e distância, e pins no mapa do jogo.
--   F6  liga/desliga a bússola e os pins
--   F7  grava sua posição em out/positions.txt (útil para relatar um marcador errado)
-- Desenvolvimento: se out/dev.txt existir, out/cmd.lua roda na thread do jogo e o
-- resultado vai para out/cmd_result.txt.

local TAG = "[CollectiblePins]"
local VERSION = "1.0.0" -- versão da release (tools/package.js confere com a tag)
local scriptDir = debug.getinfo(1, "S").source:match("^@?(.*[\\/])") or ".\\"
local outDir = scriptDir .. "..\\out\\"

local function log(fmt, ...)
    print(string.format(TAG .. " " .. fmt .. "\n", ...))
end

local function writeFile(name, text, mode)
    local f = io.open(outDir .. name, mode or "w")
    if not f then return false end
    f:write(text)
    f:close()
    return true
end

local function readFile(name)
    local f = io.open(outDir .. name, "r")
    if not f then return nil end
    local t = f:read("a")
    f:close()
    return t
end

-- Banco de marcadores: collect_db.lua (todos os colecionáveis, gerado por
-- tools/build-collect-db.js). Se ele não carregar, volta ao banco antigo só de roupas para o
-- mod continuar funcionando.
local dbName = "collect_db.lua"
local okDb, db = pcall(dofile, scriptDir .. dbName)
if not (okDb and type(db) == "table" and type(db.markers) == "table") then
    log("collect_db.lua não carregou (%s); usando outfit_db.lua", tostring(db))
    dbName = "outfit_db.lua"
    db = dofile(scriptDir .. dbName)
end
local labels = dofile(scriptDir .. "labels.lua")
local icons = dofile(scriptDir .. "icons.lua")
icons.setLog(log)
local tracker = dofile(scriptDir .. "tracker.lua")
local savefile = dofile(scriptDir .. "savefile.lua")
local ui = dofile(scriptDir .. "ui.lua")
local mappins = dofile(scriptDir .. "mappins.lua")
local live = dofile(scriptDir .. "live.lua")
local perf = dofile(scriptDir .. "perf.lua") -- desligado sem out/perf.txt

-- Coletor de lixo do Lua deste mod. O modo geracional (Lua 5.4) recolhe o lixo de vida curta
-- (o de cada tick) em coletas pequenas, sem varrer tudo de novo a cada ciclo. Para comparar
-- (docs/PERFORMANCE.md), out/gc.txt com "incremental" ou "generational" escolhe o modo.
local GC_MODE = "generational"
do
    local want = (readFile("gc.txt") or ""):match("^%s*(%a+)")
    if want == "incremental" or want == "generational" then GC_MODE = want end
    collectgarbage(GC_MODE)
    log("coletor de lixo: %s", GC_MODE)
end
-- Ligado no carregamento do mod, o modo geracional mede a memória ainda na tela inicial; depois
-- vêm o mundo, o save e os índices, e as primeiras coletas completas saem "ruins" (liberam pouco).
-- Aí o Lua fica em ciclos completos até uma coleta "boa": na rodada C3 foram duas, de 8,5 e
-- 6,2 MB, com engasgos de ~15 ms. Reentrar no modo logo depois de a bússola montar (dentro do
-- engasgo da montagem, ~5 ms) recomeça as contas com a memória do mundo já carregado.
local function restartGc()
    if GC_MODE ~= "generational" then return end
    local t0 = os.clock()
    collectgarbage("incremental")
    collectgarbage("generational")
    perf.mark("gc:recomeço", os.clock() - t0)
end

-- Mundo atual -----------------------------------------------------------------

local byWorld = {}
for _, m in ipairs(db.markers) do
    byWorld[m.world] = byWorld[m.world] or {}
    table.insert(byWorld[m.world], m)
end

local shared
local current = { worldPath = nil, worldAlias = nil }
perf.init({ log = log, outDir = outDir, worldName = function() return tostring(current.worldAlias) end })
local worldAddress, worldReady, mapLoading = nil, false, false
local LIVE_START_AFTER = 8
local function suspendWorld()
    worldAddress, worldReady = nil, false
    current.worldPath, current.worldAlias = nil, nil
    if shared then shared.pendingJob = nil end
    live.reset()
    ui.resetWorld()
    mappins.resetWorld()
    icons.resetWorld()
end

local function worldAliasFromName(fullName)
    local path = fullName and fullName:match("^World%s+([^%.]+)")
    return path, path and db.worlds[path] or nil
end

-- Troca de mapa ------------------------------------------------------------------
-- Durante a troca, o mundo antigo é destruído e coletado, e até IsValid() numa referência
-- guardada dele já derrubou o jogo. Então, do começo da troca até o mundo novo estar
-- comprovadamente rodando, mapLoading fica ligado: nada de atores, widgets ou referências
-- guardadas; só a leitura do save no disco continua.
--
-- Começo: LoadMap pre (ou InitGameState, se o pre não vier). Fim: NÃO dá para usar o
-- LoadMap post. Este UE4SS (v3.0.1, 47477f8) entrega cada callback de LoadMap só ao primeiro
-- mod que o registrou (issue #1142 do UE4SS, corrigida depois), e o BPModLoaderMod registra
-- o post antes de nós: o nosso nunca roda, e a trava ficou presa em Terras Áridas.
-- Prova do fim: o tempo real do mundo (GameplayStatics.GetRealTimeSeconds) só anda dentro de
-- UWorld::Tick, que não roda durante o LoadMap; um mundo novo começa do zero. Quando o mesmo
-- mundo é visto andando SETTLE_SECONDS do próprio relógio, o carregamento acabou e ele está
-- estável. Um prazo sozinho não serve: ele pode acabar com o mundo ainda carregando.
-- Os callbacks não leem os parâmetros (objetos remotos da troca), só mudam estado Lua e
-- registram a ordem em que chegaram (linhas "ciclo:" no log).
local SETTLE_SECONDS = 2
local loadGen, initGen, postGen = 0, -1, -1 -- troca atual; a do último InitGameState post / LoadMap post
local loadStartedAt, worldBeforeLoad = 0, nil
local LIFE_LOG_MAX = 150
local lifeLogs = 0
local function lifeLog(fmt, ...)
    if lifeLogs >= LIFE_LOG_MAX then return end
    lifeLogs = lifeLogs + 1
    log("ciclo: " .. fmt, ...)
    if lifeLogs == LIFE_LOG_MAX then log("ciclo: limite de linhas desta sessão atingido") end
end
local function sinceLoad() return os.clock() - loadStartedAt end

local function beginLoad(source)
    loadGen = loadGen + 1
    if not mapLoading then worldBeforeLoad = worldAddress end
    loadStartedAt = os.clock()
    mapLoading = true
    suspendWorld()
    lifeLog("#%d %s: troca de mapa começou; bússola, pins e leitura ao vivo suspensos", loadGen, source)
end

-- A primeira chamada a ExecuteInGameThread de cada mod registra um callback novo na lista de
-- callbacks do ProcessEvent (LuaMod.cpp do UE4SS v3.0.1: RegisterProcessEventPreCallback, sem
-- trava nenhuma). Vinda da thread do LoopAsync, ela pode realocar essa lista enquanto o game
-- thread a percorre, e o jogo cai dentro de HookedProcessEvent lendo um callback já liberado
-- (crash de 2026-12-06 na abertura, com dois mods fazendo a primeira chamada ao mesmo tempo;
-- HISTORY #26). Por isso a primeira chamada sai daqui, do game thread, de um callback de
-- InitGameState (um detour nativo, fora do laço do ProcessEvent), e nada usa ExecuteInGameThread
-- antes disso. Na tela inicial o mod não tem o que fazer; ele começa no primeiro mapa carregado.
local gameThreadReady = false
local function noop() end
local function primeGameThread()
    if gameThreadReady then return end
    ExecuteInGameThread(noop)
    gameThreadReady = true
    log("game thread pronto (primeira chamada feita do InitGameState)")
end

-- O mesmo aquecimento, para todas as categorias, na tela de carregamento (InitGameState post,
-- +0,3 s depois do LoadMap; o mundo só é reconhecido ~6 s depois, já na tela): ali um engasgo
-- não se vê. Se as texturas ainda não existirem nesse ponto, a busca do sentinela falha (~0,4 s,
-- ainda na tela de carregamento) e o aquecimento da entrada (prewarm) faz o trabalho. Depois de
-- dar certo uma vez, não se repete: a segunda busca de um caminho custa ~0.
-- A textura das latas (icons.lua, LATE) só existe depois que o mundo carrega: ela fica para o
-- aquecimento da entrada. Tentar de novo durante o carregamento só somava buscas que falham
-- (~120-230 ms cada; rodada C7).
-- Idioma dos textos do mod: o do jogo. PT-BR fica em português, qualquer outro em inglês
-- (labels.lua). Lido a cada carregamento de mapa (InitGameState post, no game thread: uma
-- chamada de função do jogo, ~0,1 ms), então trocar o idioma nas opções vale a partir do próximo
-- carregamento. out/lang.txt com "pt" ou "en" força um idioma.
local kil = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
local function toStr(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    if ok and type(r) == "string" then return r end
    return nil
end
local function setLang(l)
    if labels.setLang(l) then tracker.touch(); return true end
    return false
end
local langLogged = false
local function detectLang()
    local forced = (readFile("lang.txt") or ""):match("^%s*(%a%a)")
    local culture = forced and forced:lower()
    if not culture and kil and kil:IsValid() then
        local ok, c = pcall(function() return kil:GetCurrentCulture() end)
        culture = ok and toStr(c) or nil
    end
    local changed = setLang(labels.langOf(culture))
    if changed or not langLogged then
        langLogged = true
        log("idioma: %s%s -> %s", tostring(culture), forced and " (out/lang.txt)" or "", labels.lang())
    end
end

local loadWarmed, loadWarmTries = false, 0
local function warmIcons(cats, early)
    local ok, n, found, notes = pcall(icons.prefetch, cats, early)
    if not ok then return 0, 0, tostring(n) end
    return n or 0, found or 0, notes or ""
end
local function prewarmLoading()
    if loadWarmed or loadWarmTries >= 3 then return end
    loadWarmTries = loadWarmTries + 1
    local t0 = os.clock()
    local okF, nf = pcall(ui.warmFonts)
    local n, found, notes = warmIcons(nil, true)
    local dt = os.clock() - t0
    loadWarmed = found > 0
    perf.mark("carregamento:aquecer", dt)
    log("carregamento: %s fontes e %d de %d ícones achados em %.0f ms%s", okF and tostring(nf) or "0",
        found, n, dt * 1000, notes ~= "" and (" [" .. notes .. "]") or "")
end

if RegisterLoadMapPreHook then
    RegisterLoadMapPreHook(function() beginLoad("LoadMap pre") end)
end
if RegisterLoadMapPostHook then
    RegisterLoadMapPostHook(function()
        postGen = loadGen
        lifeLog("#%d LoadMap post (+%.2f s)", loadGen, sinceLoad())
    end)
end
RegisterInitGameStatePreHook(function()
    primeGameThread()
    if not mapLoading then beginLoad("InitGameState pre"); return end
    lifeLog("#%d InitGameState pre (+%.2f s)", loadGen, sinceLoad())
end)
RegisterInitGameStatePostHook(function()
    primeGameThread()
    if not mapLoading then beginLoad("InitGameState post") end
    initGen = loadGen
    suspendWorld()
    lifeLog("#%d InitGameState post (+%.2f s)", loadGen, sinceLoad())
    pcall(detectLang)
    prewarmLoading()
end)

-- O Engine vive durante todo o processo. O viewport, o mundo e o controle podem trocar
-- no carregamento; os objetos desses três não são guardados entre as chamadas.
local GameplayStatics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local engine, nextEngineSearch = nil, 0
local function findEngine()
    if not engine and os.time() >= nextEngineSearch then
        nextEngineSearch = os.time() + 60
        local found = FindFirstOf("Engine")
        if found and found:IsValid() then engine = found end
    end
    return engine
end

local function getViewport()
    if mapLoading then return nil end
    local e = findEngine()
    local viewport = e and e.GameViewport
    if viewport and viewport:IsValid() then return viewport end
end

-- Durante a troca o laço do mundo só faz isto: Engine -> viewport -> mundo para onde o
-- viewport aponta agora (o próprio motor zera esse ponteiro antes de coletar o mundo antigo)
-- e o tempo real desse mundo. Nada guardado de antes. A busca geral pelo Engine (se ainda não
-- foi achado) espera o InitGameState do mundo novo, depois da coleta do antigo.
local settle = nil -- { gen, addr, base, real }: amostras do mesmo mundo nesta troca
local function watchLoad()
    local e = engine or (initGen == loadGen and findEngine()) or nil
    local viewport = e and e.GameViewport
    local w = viewport and viewport:IsValid() and viewport.World or nil
    if not (w and w:IsValid()) then
        if settle then lifeLog("#%d viewport sem mundo (+%.2f s)", loadGen, sinceLoad()) end
        settle = nil
        return
    end
    local addr = w:GetAddress()
    local real = GameplayStatics:GetRealTimeSeconds(w)
    local s = settle
    -- Outro mundo, outra troca ou relógio que voltou (mundo novo no mesmo endereço): recomeça.
    if not (s and s.gen == loadGen and s.addr == addr and real >= s.real) then
        settle = { gen = loadGen, addr = addr, base = real, real = real }
        lifeLog("#%d viewport aponta para %s mundo (relógio do mundo em %.1f s; +%.2f s)", loadGen,
            addr == worldBeforeLoad and "o mesmo" or "outro", real, sinceLoad())
        return
    end
    s.real = real
    if real - s.base < SETTLE_SECONDS then return end
    settle = nil
    mapLoading = false
    lifeLog("#%d mundo estável: andou %.1f s desde a primeira amostra; InitGameState post %s, LoadMap post %s; retomando (+%.2f s)",
        loadGen, real - s.base, initGen == loadGen and "veio" or "não veio",
        postGen == loadGen and "veio" or "não veio", sinceLoad())
end

local function getPc()
    local viewport = getViewport()
    if not viewport then return nil end
    local p = GameplayStatics:GetPlayerController(viewport, 0)
    if p and p:IsValid() then return p end
end

local function isCurrentWorldReady()
    if not worldReady or mapLoading then return false end
    local viewport = getViewport()
    local w = viewport and viewport.World
    return w and w:IsValid() and w:GetAddress() == worldAddress
end

-- Posição de um ator sem K2_GetActorLocation. Chamar uma função do jogo pelo nome custa mais
-- quanto mais funções a classe tem: 500 µs na personagem e 110 µs num objeto do mundo, contra
-- 18 µs para ler as propriedades abaixo (devcmds/probe_costs.lua e probe_rootloc.lua,
-- 2026-12-06). A posição relativa do componente raiz é a do mundo quando ele não está preso a
-- outro componente (diferença 0,0 na personagem e nos 253 objetos soltos de Terras Áridas);
-- preso (AttachParent válido: 55 dos 308 objetos, atores filhos), vale a função do jogo.
local function rootLocation(a)
    local root = a.RootComponent
    if not (root and root:IsValid()) then return nil end
    local parent = root.AttachParent
    if parent and parent:IsValid() then return nil end
    local l = root.RelativeLocation
    return l.X, l.Y, l.Z
end
local function actorLocation(a)
    local ok, x, y, z = pcall(rootLocation, a)
    if ok and x then return x, y, z end
    local l = a:K2_GetActorLocation()
    return l.X, l.Y, l.Z
end

-- isCurrentWorldReady() e getPc() numa passada só pelo viewport (a bússola chama ~30 vezes por
-- segundo, e cada leitura de objeto do jogo custa microssegundos e vira lixo no Lua).
local function readyPc()
    if not worldReady or mapLoading then return nil end
    local viewport = getViewport()
    if not viewport then return nil end
    local w = viewport.World
    if not (w and w:IsValid() and w:GetAddress() == worldAddress) then return nil end
    local p = GameplayStatics:GetPlayerController(viewport, 0)
    if p and p:IsValid() then return p end
end

-- Estado compartilhado com a bússola e os pins -------------------------------------
-- Nomes e cores por categoria ficam em labels.lua.

shared = {
    enabled = true,
    maxShown = 4,
    log = log,
    name = function(m) return labels.name(m, tracker) end,
    category = labels.category,
    word = labels.word,
    color = labels.color,
    text = labels.text, -- textos fixos da bússola e do mapa, no idioma do jogo
    setLang = setLang,  -- "pt" ou "en" (canal de desenvolvimento: testes e screenshots)
    icons = icons, -- ícones do jogo por categoria (só dentro de um Tick)
    isDone = function(m) return tracker.isDone(m) end,
    isBlocked = function(m) return tracker.isOff(m) end,
    version = tracker.version,
    currentMarkers = function() return current.worldAlias and byWorld[current.worldAlias] or nil end,
    worldReady = isCurrentWorldReady,
    -- Só as travas do Lua (sem chamar o jogo): para quem roda a cada frame e confere o mundo
    -- de verdade com worldReady() algumas vezes por segundo.
    flagsReady = function() return worldReady and not mapLoading end,
    readyPc = readyPc,
    location = actorLocation,
    onBuilt = restartGc,
    worldPath = function() return current.worldPath end,
    getPc = getPc,
    ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary"),
    perf = perf,
}

-- Inicialização ---------------------------------------------------------------

tracker.install({ log = log, outDir = outDir, markers = db.markers, getPc = getPc, perf = perf })

-- Fonte principal do que já foi pego: o arquivo do save no disco (savefile.lua). Uma etapa a
-- cada meio segundo, fora do jogo: olhada a cada 5 s, leitura e análise só quando o arquivo
-- mudou. Não toca em objetos do jogo.
local SAVE_TICK = 0.5
local saveWatch = savefile.watcher({
    log = log,
    tickSeconds = SAVE_TICK,
    apply = function(facts)
        local added, report = tracker.applySave(facts)
        log("save no disco: +%d novos [%s, etapa mais longa %.0f ms]", added, report, facts.stats.longest or 0)
    end,
})
local saveWatchErr = false
LoopAsync(math.floor(SAVE_TICK * 1000), function()
    local ok, err = perf.run("async:save", saveWatch.tick)
    if not ok and not saveWatchErr then saveWatchErr = true; log("save no disco: %s", tostring(err)) end
    return false
end)
local okU, errU = pcall(function() ui.install(shared) end)
log("bússola: %s", okU and "ok" or tostring(errU))
local okM, errM = pcall(function() mappins.install(shared) end)
if not okM then log("pins do mapa: %s", tostring(errM)) end

local function describePlayer()
    local p = getPc()
    if not p then return "sem PlayerController" end
    local pawn = p.Pawn
    local pos, zone = "(sem pawn)", "?"
    if pawn and pawn:IsValid() then
        local l = pawn:K2_GetActorLocation()
        pos = string.format("(%.0f, %.0f, %.0f)", l.X, l.Y, l.Z)
        pcall(function() zone = pawn.CurrentZoneVolume.ZoneAlias:ToString() end)
    end
    return string.format("%s %s zona=%s mundo=%s", tostring(current.worldPath), pos, zone, tostring(current.worldAlias))
end

-- Leitura do save em MEMÓRIA: só quando o arquivo do save não foi encontrado ou ainda não foi
-- lido (saveWatch.ok()). Ela costuma achar só um esboço; o arquivo é o caminho principal.
-- Quando ler o save. O save completo só existe por uns 20 s depois de entrar no mapa (o jogo
-- o descarta na limpeza de memória seguinte: a 18-19 s ainda estava lá, a 22 s não), e lê-lo
-- enquanto o jogo ainda mexe nele derruba o jogo (a 3 s do menu e a 6 s da entrada no mapa;
-- a 11 s deu certo). Então lemos uma vez por carregamento, num mundo com marcadores, com a
-- personagem no mapa, pelo menos 9 s depois de entrar e com o jogo parado de carregar/gravar
-- há 3 s (o PlayerController aponta para o save só enquanto carrega ou grava): ~12 s.
-- Achar o save exige uma busca geral (~0,4 s, uma vez). Se ele já tiver sumido, vale o que
-- ficou gravado em out/collected.txt; viagens entre mapas não leem de novo, e os ganchos ao
-- vivo do tracker acompanham itens e caixas.
-- O jogo também grava ao chegar no mapa (o arquivo do save muda nessa hora), e isso pode
-- segurar o contexto até ~19 s: aí a leitura aos 22 s já não acha o save completo. Enquanto
-- nenhum save completo tiver sido lido desde o menu principal, cada gravação que termina arma
-- mais uma tentativa, sempre com a mesma espera de 3 s com o jogo livre.
local SCAN_AFTER = 9
local IDLE_BEFORE_READ = 3
local worldEnteredAt = 0
local armed, fullSinceLobby, idleSince = false, false, nil
local ctxBusy, ctxSince = false, 0
local checking = false

local function readSaves()
    -- A leitura roda no tick seguro, um pouco depois de agendada: confere de novo.
    if #tracker.contextSaves() > 0 then armed = true; idleSince = nil; return end
    local t0 = os.clock()
    local all = FindAllOf("SBSaveGame") or {}
    local findMs = (os.clock() - t0) * 1000
    local ok, added, report, full = pcall(tracker.scanList, all)
    if ok and full then fullSinceLobby = true end
    log("save em memória (%d s no mapa): %s (busca %.0f ms)%s", os.time() - worldEnteredAt,
        ok and string.format("+%d novos [%s]", added, report) or tostring(added),
        findMs, (ok and not full) and " (sem save completo)" or "")
end

-- Cada ExecuteInGameThread deste UE4SS (47477f8) deixa a função passada presa para sempre no
-- registro do Lua: o func_ref de LuaMod.cpp nunca é solto. Uma closure nova por chamada fica
-- inteira na memória (~330 bytes esta, com seus upvalues; medido em 2026-12-06). Por isso as
-- chamadas periódicas passam sempre a mesma função, criada uma vez: sobra uma entrada de
-- registro por chamada (~16 bytes). Nunca chame ExecuteInGameThread de dentro do game thread
-- (de uma função já agendada ou de um gancho): o UE4SS cresce a fila de ações enquanto a
-- percorre e lê memória liberada (crash de 2026-12-06 com 3000 chamadas num comando de dev).
-- A primeira busca de cada caminho na sessão custa 20-200 ms, e a segunda ~0
-- (devcmds/probe_find_cost.lua). As das fontes e dos ícones das categorias deste mundo saem
-- aqui, logo que o mundo é reconhecido, junto dos engasgos do próprio carregamento: a bússola
-- (8 s depois, já com você jogando) e o mapa só pegam o resultado.
local function prewarm(list)
    local t0 = os.clock()
    local cats = {}
    for _, m in ipairs(list) do cats[labels.category(m)] = true end
    pcall(ui.prefetchFonts)
    local n, found, notes = warmIcons(cats)
    local dt = os.clock() - t0
    perf.mark("entrada:aquecer", dt)
    log("entrada: fontes e %d de %d ícones achados em %.0f ms%s", found, n, dt * 1000,
        notes ~= "" and (" [" .. notes .. "]") or "")
end

local function observeOnce()
    -- Conferido aqui, na thread do jogo: a troca pode ter começado com a chamada na fila.
    if mapLoading then
        worldReady = false
        local ok, err = pcall(watchLoad)
        if not ok then lifeLog("#%d erro ao conferir o mundo: %s", loadGen, tostring(err)) end
        checking = false
        return
    end
    worldReady = false
    pcall(function()
        local viewport = getViewport()
        local w = viewport and viewport.World
        -- Mundo que some ou troca sem LoadMap pre nem InitGameState (um callback que não
        -- chegou) também é troca: suspende e espera o mundo seguinte firmar.
        if not (w and w:IsValid()) then
            if worldAddress then beginLoad("mundo sumiu sem aviso") else suspendWorld() end
            return
        end
        local address = w:GetAddress()
        if address ~= worldAddress and worldAddress then beginLoad("mundo trocou sem aviso"); return end
        if address ~= worldAddress then
            suspendWorld()
            local name = w:GetFullName()
            worldAddress = address
            current.worldPath, current.worldAlias = worldAliasFromName(name)
            local n = current.worldAlias and byWorld[current.worldAlias] and #byWorld[current.worldAlias] or 0
            log("mundo: %s -> %s (%d marcadores)", tostring(current.worldPath), tostring(current.worldAlias), n)
            if loadGen > 0 then lifeLog("#%d mundo reconhecido (+%.2f s)", loadGen, sinceLoad()) end
            if current.worldAlias and byWorld[current.worldAlias] then prewarm(byWorld[current.worldAlias]) end
            worldEnteredAt = os.time()
            idleSince = nil
            ctxBusy = false
            if current.worldPath and current.worldPath:find("Lobby") then fullSinceLobby = false end
            armed = not fullSinceLobby
        end
        if not (current.worldAlias and byWorld[current.worldAlias]) then return end
        local p = getPc()
        local pawn = p and p.Pawn
        if not (pawn and pawn:IsValid()) then idleSince = nil; return end
        -- Só olha os ponteiros de contexto (barato); nunca lê o save enquanto estão ativos.
        -- O gancho no Tick da personagem é preso já agora, logo que o mundo é reconhecido, e não
        -- quando a bússola liga (8 s depois): a primeira busca de um caminho custa 20-200 ms
        -- (devcmds/probe_find_cost.lua), e aqui ela cai junto dos engasgos do próprio
        -- carregamento, não no meio do jogo. A bússola só monta com worldReady.
        if not ui.hasTick() then pcall(ui.attach, p) end
        local busy = tracker.saveBusy(p)
        if busy ~= ctxBusy then
            ctxBusy = busy
            if busy then
                ctxSince = os.time()
                log("save: jogo carregando/gravando (%d s no mapa)", os.time() - worldEnteredAt)
            else
                log("save: jogo livre (%d s no mapa, ocupado por %d s)", os.time() - worldEnteredAt, os.time() - ctxSince)
                saveWatch.poke() -- o arquivo deve ter mudado: olha já
                if not fullSinceLobby and not armed and not saveWatch.ok() then
                    armed = true
                    log("save: nova tentativa de leitura depois da gravação")
                end
            end
        end
        worldReady = not busy and os.time() - worldEnteredAt >= LIVE_START_AFTER
        if worldReady then
            ui.attach(p)
            if okM then pcall(mappins.attach, p) end
        end
        if not armed or saveWatch.ok() then return end
        if os.time() - worldEnteredAt < SCAN_AFTER then return end
        if busy then idleSince = nil; return end
        idleSince = idleSince or os.time()
        if os.time() - idleSince < IDLE_BEFORE_READ then return end
        armed = false
        -- Ler o save também no tick seguro, quando houver um.
        if ui.hasTick() then
            local scheduledWorld = worldAddress
            shared.pendingJob = function()
                if worldAddress == scheduledWorld and isCurrentWorldReady() then readSaves() end
            end
        else
            readSaves()
        end
    end)
    checking = false
end

-- Sempre a mesma função (veja acima), medida por perf.lua quando ligado.
local function observeTimed()
    local ok, err = perf.run("observe", observeOnce)
    if not ok then checking = false; log("observar: erro: %s", tostring(err)) end
end
LoopAsync(1000, function()
    if checking or not gameThreadReady then return false end
    checking = true
    ExecuteInGameThread(observeTimed)
    return false
end)

-- Ao vivo: estado dos objetos perto de você, no game thread, duas vezes por segundo (dez perto de uma
-- lata solta; veja live.due). Só leituras (live.lua).
-- O caminho principal é o tick seguro da bússola: ui.lua chama shared.gameTick a cada ~33 ms
-- de dentro do gancho no Tick da personagem, que já roda no game thread. Cada
-- ExecuteInGameThread deste UE4SS (47477f8) deixa a função presa para sempre no registro do Lua:
-- o func_ref de LuaMod.cpp nunca é solto, só o da thread. Isso dá ~170 bytes por chamada, e 10
-- chamadas por segundo eram ~1,9 KB/s (medido em 2026-12-06). Com o jogo pausado (menus,
-- lendo um documento) esse tick para; aí um ExecuteInGameThread por segundo continua lendo.
local LIVE_EVERY, LIVE_FALLBACK_EVERY = 0.1, 1.0
local okL = live.init({ tracker = tracker, log = log, markers = db.markers, perf = perf, location = actorLocation })
log("ao vivo: %s", okL and "ok" or "classe SBZoneEnvActor não encontrada")
if okL then
    local lastLive, liveErr, liveBusy = -math.huge, 0, false
    local function livePass() -- criada uma vez: uma closure nova por passada era lixo à toa
        local p = readyPc()
        if p and not tracker.saveBusy(p) then live.tick(p, current.worldAlias) end
    end
    local function runLive()
        lastLive = os.clock()
        local ok, err = perf.run("live", livePass)
        if not ok then
            liveErr = liveErr + 1
            if liveErr <= 5 then log("ao vivo: erro: %s", tostring(err)) end
        end
    end
    -- live.due (só Lua) diz se há algo a fazer: a passada nos objetos a cada meio segundo, a
    -- busca de latas, ou uma lata a menos de 5 m (aí 10 vezes por segundo). Sem nada a fazer,
    -- nem pede o controle ao jogo. A posição vem da bússola, lida neste mesmo tick.
    local lastTickPath = -math.huge
    shared.gameTick = function(now)
        lastTickPath = now
        if worldReady and now - lastLive >= LIVE_EVERY and live.due(now, shared.player) then runLive() end
    end
    local scheduledWorld
    local function liveFallback()
        -- A troca pode ter começado, ou o tick da bússola ter voltado, com a chamada na fila.
        if worldAddress == scheduledWorld and os.clock() - math.max(lastLive, lastTickPath) >= LIVE_FALLBACK_EVERY then runLive() end
        liveBusy = false
    end
    LoopAsync(250, function()
        if liveBusy or not worldReady or not gameThreadReady or os.clock() - math.max(lastLive, lastTickPath) < LIVE_FALLBACK_EVERY then return false end
        liveBusy = true
        scheduledWorld = worldAddress
        ExecuteInGameThread(liveFallback) -- sempre a mesma função (veja observeOnce)
        return false
    end)
end

RegisterKeyBind(Key.F6, function()
    shared.enabled = not shared.enabled
    log("bússola e pins: %s", shared.enabled and "ligados" or "desligados")
end)

local function logPosition()
    local line = os.date() .. " " .. describePlayer() .. "\n"
    writeFile("positions.txt", line, "a")
    log("posição: %s", line)
end
RegisterKeyBind(Key.F7, function() if gameThreadReady then ExecuteInGameThread(logPosition) end end) -- mesma função sempre

-- Ferramentas de desenvolvimento ------------------------------------------------

if readFile("dev.txt") then
    local env = setmetatable({ writeFile = writeFile, log = log, db = db, tracker = tracker, ui = ui, live = live, shared = shared, current = current, scriptDir = scriptDir, outDir = outDir, getPc = getPc }, { __index = _G })
    local busy, pendingCode = false, nil
    -- Sempre a mesma função (veja observeOnce); o código vem por pendingCode.
    local function runCmd()
        local code = pendingCode
        pendingCode = nil
        local buf = {}
        env.out = function(...)
            local parts = {}
            for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
            buf[#buf + 1] = table.concat(parts, "\t")
        end
        local t0 = os.clock()
        local chunk, cerr = load(code, "cmd", "t", env)
        if not chunk then buf[#buf + 1] = "ERRO de compilacao: " .. tostring(cerr)
        else
            local ok, err = perf.run("devcmd", chunk)
            if not ok then buf[#buf + 1] = "ERRO: " .. tostring(err) end
        end
        buf[#buf + 1] = string.format("-- fim (%.2fs)", os.clock() - t0)
        writeFile("cmd_result.txt", table.concat(buf, "\n") .. "\n")
        busy = false
    end
    LoopAsync(1000, function()
        if busy or not gameThreadReady then return false end
        local code = readFile("cmd.lua")
        if not code then return false end
        os.remove(outDir .. "cmd.lua")
        busy = true
        pendingCode = code
        ExecuteInGameThread(runCmd)
        return false
    end)
    writeFile("cmd_ready.txt", os.date() .. "\n")
    log("modo de desenvolvimento ligado")
end

log("v%s carregado: %d marcadores em %d mundos (%s)", VERSION, #db.markers, (function() local c = 0 for _ in pairs(byWorld) do c = c + 1 end return c end)(), dbName)
