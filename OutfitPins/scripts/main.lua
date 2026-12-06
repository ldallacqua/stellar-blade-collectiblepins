-- OutfitPins: mostra os colecionáveis que você ainda não pegou no mapa atual (roupas, latas,
-- pen drives, documentos, senhas, exospines, equipamentos, núcleos, módulos, caixas e baús):
-- uma bússola no topo da tela, com direção e distância, e pins no mapa do jogo.
--   F6  liga/desliga a bússola e os pins
--   F7  grava sua posição em out/positions.txt (útil para relatar um marcador errado)
-- Desenvolvimento: se out/dev.txt existir, out/cmd.lua roda na thread do jogo e o
-- resultado vai para out/cmd_result.txt.

local TAG = "[OutfitPins]"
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

-- Mundo atual -----------------------------------------------------------------

local byWorld = {}
for _, m in ipairs(db.markers) do
    byWorld[m.world] = byWorld[m.world] or {}
    table.insert(byWorld[m.world], m)
end

local current = { worldPath = nil, worldAlias = nil }

local function worldAliasFromName(fullName)
    local path = fullName and fullName:match("^World%s+([^%.]+)")
    return path, path and db.worlds[path] or nil
end

-- Procurar objetos varrendo o jogo inteiro (FindFirstOf/FindAllOf) custa ~400 ms de tela
-- travada. O PlayerController vem do GameState de cada mapa (gancho de início de mapa, na
-- thread do jogo) via GameplayStatics.GetPlayerController, que é barato. A busca só fica de
-- reserva para quando o mod é carregado com um mapa já aberto, no máximo a cada 60 s.
local GameplayStatics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local pc, gameState, nextPcSearch = nil, nil, 0

pcall(function()
    RegisterInitGameStatePostHook(function(gs)
        pcall(function() gameState = gs:get() end)
        pc = nil
    end)
end)

local function getPc()
    if pc and pc:IsValid() then return pc end
    pc = nil
    if gameState and gameState:IsValid() then
        local ok, p = pcall(function() return GameplayStatics:GetPlayerController(gameState, 0) end)
        if ok and p and p:IsValid() then pc = p; return pc end
        return nil
    end
    if os.time() < nextPcSearch then return nil end
    nextPcSearch = os.time() + 60
    local p = FindFirstOf("PlayerController")
    if p and p:IsValid() then pc = p end
    return pc
end

-- Estado compartilhado com a bússola e os pins -------------------------------------
-- Nomes e cores por categoria ficam em labels.lua.

local shared = {
    enabled = true,
    maxShown = 4,
    log = log,
    name = function(m) return labels.name(m, tracker) end,
    category = labels.category,
    word = labels.word,
    color = labels.color,
    icons = icons, -- ícones do jogo por categoria (só dentro de um Tick)
    isDone = function(m) return tracker.isDone(m) end,
    isBlocked = function(m) return tracker.isOff(m) end,
    currentMarkers = function() return current.worldAlias and byWorld[current.worldAlias] or nil end,
    worldPath = function() return current.worldPath end,
    getPc = getPc,
    ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary"),
}

-- Inicialização ---------------------------------------------------------------

tracker.install({ log = log, outDir = outDir, markers = db.markers, getPc = getPc })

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
    local ok, err = pcall(saveWatch.tick)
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
local lastWorldName = nil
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

LoopAsync(1000, function()
    if checking then return false end
    checking = true
    ExecuteInGameThread(function()
        pcall(function()
            local p = getPc()
            if not p then return end
            local w = p:GetWorld()
            local name = w and w:IsValid() and w:GetFullName() or nil
            if name ~= lastWorldName then
                lastWorldName = name
                current.worldPath, current.worldAlias = worldAliasFromName(name)
                local n = current.worldAlias and byWorld[current.worldAlias] and #byWorld[current.worldAlias] or 0
                log("mundo: %s -> %s (%d marcadores)", tostring(current.worldPath), tostring(current.worldAlias), n)
                worldEnteredAt = os.time()
                idleSince = nil
                ctxBusy = false
                if current.worldPath and current.worldPath:find("Lobby") then fullSinceLobby = false end
                armed = not fullSinceLobby
            end
            if not (current.worldAlias and byWorld[current.worldAlias]) then return end
            local pawn = p.Pawn
            if not (pawn and pawn:IsValid()) then idleSince = nil; return end
            if os.time() - worldEnteredAt >= 3 then
                ui.attach(p)
                if okM then pcall(mappins.attach, p) end
            end
            -- Só olha os ponteiros de contexto (barato); nunca lê o save enquanto estão ativos.
            local busy = #tracker.contextSaves() > 0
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
            if not armed or saveWatch.ok() then return end
            if os.time() - worldEnteredAt < SCAN_AFTER then return end
            if busy then idleSince = nil; return end
            idleSince = idleSince or os.time()
            if os.time() - idleSince < IDLE_BEFORE_READ then return end
            armed = false
            -- Ler o save também no tick seguro, quando houver um.
            if ui.hasTick() then shared.pendingJob = readSaves else readSaves() end
        end)
        checking = false
    end)
    return false
end)

-- Ao vivo: estado dos objetos perto de você, 10 vezes por segundo, no game thread (anda também
-- com o jogo pausado, lendo um documento). Só leituras (live.lua).
local okL = live.init({ tracker = tracker, log = log, markers = db.markers })
log("ao vivo: %s", okL and "ok" or "classe SBZoneEnvActor não encontrada")
if okL then
    local liveBusy, liveErr = false, 0
    LoopAsync(100, function()
        if liveBusy then return false end
        liveBusy = true
        ExecuteInGameThread(function()
            local ok, err = pcall(function() live.tick(getPc(), current.worldAlias and byWorld[current.worldAlias] and current.worldAlias or nil) end)
            if not ok then
                liveErr = liveErr + 1
                if liveErr <= 5 then log("ao vivo: erro: %s", tostring(err)) end
            end
            liveBusy = false
        end)
        return false
    end)
end

RegisterKeyBind(Key.F6, function()
    shared.enabled = not shared.enabled
    log("bússola e pins: %s", shared.enabled and "ligados" or "desligados")
end)

RegisterKeyBind(Key.F7, function()
    ExecuteInGameThread(function()
        local line = os.date() .. " " .. describePlayer() .. "\n"
        writeFile("positions.txt", line, "a")
        log("posição: %s", line)
    end)
end)

-- Ferramentas de desenvolvimento ------------------------------------------------

if readFile("dev.txt") then
    local env = setmetatable({ writeFile = writeFile, log = log, db = db, tracker = tracker, ui = ui, live = live, shared = shared, current = current, scriptDir = scriptDir, outDir = outDir, getPc = getPc }, { __index = _G })
    local busy = false
    LoopAsync(1000, function()
        if busy then return false end
        local code = readFile("cmd.lua")
        if not code then return false end
        os.remove(outDir .. "cmd.lua")
        busy = true
        ExecuteInGameThread(function()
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
                local ok, err = pcall(chunk)
                if not ok then buf[#buf + 1] = "ERRO: " .. tostring(err) end
            end
            buf[#buf + 1] = string.format("-- fim (%.2fs)", os.clock() - t0)
            writeFile("cmd_result.txt", table.concat(buf, "\n") .. "\n")
            busy = false
        end)
        return false
    end)
    writeFile("cmd_ready.txt", os.date() .. "\n")
    log("modo de desenvolvimento ligado")
end

log("carregado: %d marcadores em %d mundos (%s)", #db.markers, (function() local c = 0 for _ in pairs(byWorld) do c = c + 1 end return c end)(), dbName)
