-- CollectiblePins savefile: lê o arquivo do save do jogo no disco (StellarBladeSave00.sav).
--
-- Por que o arquivo e não a memória: o save completo em memória quase nunca está lá quando o
-- mod olha (depois de "Continuar" só existe um esboço, e as gravações rápidas passam entre duas
-- olhadas). O arquivo muda a cada gravação, e lê-lo não toca em nenhum objeto do jogo.
--
-- Onde fica: %LOCALAPPDATA%\SB\Saved\SaveGames\<SteamID64>\StellarBladeSave00.sav. O SteamID64
-- sai de steam_autocloud.vdf ("accountid" + 76561197960265728). Nunca registrar o caminho nem o
-- id no log: são dados pessoais.
--
-- Formato (GVAS, ver docs/ENGINE-AND-UE4SS-NOTES.md §7): FString = int32 tamanho (com o \0) +
-- bytes + \0. Cada propriedade: Nome, Tipo, int32 tamanho, int32 índice, cabeçalho do tipo,
-- byte "tem guid", valor. Em vez de decodificar a árvore inteira, procura as sequências exatas
-- Nome+Tipo das poucas propriedades que interessam (string.find sem padrão, em C) e lê o valor
-- logo depois. Os eventos são ordenados pela posição e lidos em ordem, como em
-- tools/debug/savestate.js (manter os dois iguais).
--
-- Cuidado com o arquivo: o UE4 grava o save abrindo o arquivo sem compartilhamento, então se o
-- arquivo estiver aberto por nós bem nessa hora, a gravação do jogo falha. Por isso:
--   * a olhada (a cada PROBE_EVERY s) só abre, pega o tamanho e os últimos TAIL bytes e fecha
--     (~0,3 ms). O fim do arquivo tem PlayTime e DateTime, que mudam a cada gravação;
--   * a leitura inteira (~3,4 MB, ~6-10 ms) só acontece quando a olhada mudou e depois ficou
--     igual por uma olhada (a gravação terminou);
--   * se o jogo estiver gravando, abrir falha e a olhada fica para a próxima.
-- A análise roda em etapas (uma por chamada de tick()), para não segurar o Lua por muito tempo:
-- os ganchos do jogo esperam enquanto o Lua do mod está ocupado.
local M = {}

local STEAM64_BASE = 76561197960265728
local SAVE_NAME = "StellarBladeSave00.sav"
local TAIL = 256 * 1024
local PROBE_EVERY = 5

local function fstr(s) return string.pack("<i4", #s + 1) .. s .. "\0" end

-- Ordem só para leitura; o processamento usa a posição no arquivo.
local PATTERNS = {
    { "ach", fstr("AchievementAlias") .. fstr("NameProperty"), "name" },
    { "done", fstr("bCompleted") .. fstr("BoolProperty"), "bool" },
    { "item", fstr("ItemAlias") .. fstr("NameProperty"), "name" },
    { "state", fstr("EnvStateSlotTag") .. fstr("NameProperty"), "name" },
    { "act", fstr("EnvActivate") .. fstr("ByteProperty"), "byte" },
    { "loc", fstr("ActorLocation") .. fstr("StructProperty"), "vector" },
    { "env", fstr("EnvAlias") .. fstr("NameProperty"), "name" },
    { "drop", fstr("bDropedReward") .. fstr("BoolProperty"), "bool" },
    -- Inimigos (ZoneNpcStorageList): EventSpawnId, CharacterDataAlias, ActorLocation, LifeState.
    { "npc", fstr("EventSpawnId") .. fstr("IntProperty"), "int" },
    { "life", fstr("LifeState") .. fstr("IntProperty"), "int" },
    -- Itens soltos (ZoneEventItemStorageList): EventSpawnAlias, ..., bGetStorage (pegou).
    { "spawn", fstr("EventSpawnAlias") .. fstr("NameProperty"), "name" },
    { "got", fstr("bGetStorage") .. fstr("BoolProperty"), "bool" },
}
M.PATTERNS = PATTERNS

local unpack, sub, byte, find = string.unpack, string.sub, string.byte, string.find

-- FString ASCII em i (índice Lua do int32 de tamanho). Devolve texto, índice depois dele.
local function readStr(d, i)
    if i + 3 > #d then return nil end
    local len = unpack("<i4", d, i)
    if len < 1 or len > 1024 or i + 3 + len > #d then return nil end
    return sub(d, i + 4, i + 2 + len), i + 4 + len
end

-- e = índice Lua do último byte do Tipo. Depois dele: int32 tamanho, int32 índice.
local READ = {
    name = function(d, e)
        return (readStr(d, e + 10)) -- e+9 é o byte "tem guid"
    end,
    bool = function(d, e)
        local b = byte(d, e + 9)    -- BoolProperty: o valor vem antes do byte "tem guid"
        if b == nil then return nil end
        return b ~= 0
    end,
    byte = function(d, e)
        local enum, j = readStr(d, e + 9)
        if not enum then return nil end
        if enum == "None" then return byte(d, j + 1) end -- byte cru (j é o "tem guid")
        return (readStr(d, j + 1))
    end,
    int = function(d, e)
        if e + 13 > #d then return nil end
        return (unpack("<i4", d, e + 10)) -- e+9 é o byte "tem guid"
    end,
    vector = function(d, e)
        local sname, j = readStr(d, e + 9)
        if sname ~= "Vector" then return nil end
        j = j + 16 + 1 -- guid da struct + byte "tem guid"
        if j + 11 > #d then return nil end
        local x, y, z = unpack("<fff", d, j)
        return { x, y, z }
    end,
}

-- Caminho do arquivo do save, ou nil e o motivo (sem dados pessoais no motivo).
local cachedPath = nil
function M.path()
    if cachedPath then return cachedPath end
    local base = os.getenv("LOCALAPPDATA")
    if not base or base == "" then return nil, "sem LOCALAPPDATA" end
    local dir = base .. "\\SB\\Saved\\SaveGames\\"
    local f = io.open(dir .. "steam_autocloud.vdf", "r")
    if not f then return nil, "sem steam_autocloud.vdf" end
    local txt = f:read("a") or ""
    f:close()
    local id = tonumber(txt:match('"accountid"%s*"(%d+)"') or "")
    if not id then return nil, "accountid não encontrado" end
    local p = dir .. string.format("%d", STEAM64_BASE + id) .. "\\" .. SAVE_NAME
    local g = io.open(p, "rb")
    if not g then return nil, "arquivo do save não encontrado" end
    g:close()
    cachedPath = p
    return p
end

-- Olhada rápida: tamanho e os últimos TAIL bytes (nil se o arquivo não abrir agora).
function M.probe(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local n = f:seek("end")
    local tail = nil
    if n and n > TAIL and f:seek("set", n - TAIL) then tail = f:read(TAIL) end
    f:close()
    return n, tail
end

function M.read(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local d = f:read("a")
    f:close()
    return d
end

-- Lê o conteúdo do save. Devolve fatos:
--   items[alias] = true        inventário ou Acquire_Item_<alias> completa
--   ach[conquista] = true      Ach_Album_Unlock_* completa
--   env[alias] = { state = "Open" | "" , act = "ESBObject_Disable" | número | nil,
--                  loc = {x,y,z} | nil (só fora de Off e diferente de 0,0,0), dropped = bool,
--                  real = a entrada tinha posição diferente de 0,0,0 }
--   ach[conquista] = true      qualquer outra conquista completa (chefe derrotado, foto tirada...)
--   npc[EventSpawnId] = { life = LifeState (1 vivo, 5 morto), loc = {x,y,z} | nil }
--   got[ponto de spawn do item] = true   item solto já pego (bGetStorage)
--   stats = { ach, achDone, acqPending, album, inv, env, npc, got, events, ms (só as etapas), longest }
-- yield (opcional) é chamado entre as etapas, para dividir o trabalho.
function M.parse(d, yield)
    -- Tempo só das etapas (sem a espera entre elas) e a etapa mais longa.
    local busy, longest, t0 = 0, 0, os.clock()
    local function pause()
        local dt = os.clock() - t0
        busy, longest = busy + dt, math.max(longest, dt)
        if yield then yield() end
        t0 = os.clock()
    end
    local events = {}
    for _, p in ipairs(PATTERNS) do
        local key, pat, rd = p[1], p[2], READ[p[3]]
        local init = 1
        while true do
            local s, e = find(d, pat, init, true)
            if not s then break end
            events[#events + 1] = { s, key, rd(d, e) }
            init = e + 1
        end
        pause()
    end
    table.sort(events, function(a, b) return a[1] < b[1] end)
    pause()

    local items, ach, env, npc, got = {}, {}, {}, {}, {}
    local st = { ach = 0, achDone = 0, acqPending = 0, album = 0, inv = 0, env = 0, npc = 0, got = 0 }
    local curAch, curEnv, curName, pState, pAct, curNpc, npcLoc, curSpawn
    local function finishEnv()
        if not curEnv then return end
        -- Entradas com posição real vencem cópias vazias do mesmo objeto em outra zona.
        -- Em empate, fica a última; a recompensa pode ter saído em qualquer entrada.
        local old = env[curName]
        if old and old.real and not curEnv.real then
            old.dropped = old.dropped or curEnv.dropped
        else
            curEnv.dropped = curEnv.dropped or (old and old.dropped) or false
            env[curName] = curEnv
        end
        curEnv, curName = nil, nil
    end
    for i = 1, #events do
        local ev = events[i]
        local key, v = ev[2], ev[3]
        if key == "ach" then
            if v then curAch = v; st.ach = st.ach + 1 end
        elseif key == "done" then
            if curAch and v ~= nil then
                if v then st.achDone = st.achDone + 1 end
                local it = curAch:match("^Acquire_Item_(.+)$")
                if it then
                    if v then items[it] = true else st.acqPending = st.acqPending + 1 end
                end
                if v and not it then
                    ach[curAch] = true
                    if curAch:sub(1, 17) == "Ach_Album_Unlock_" then st.album = st.album + 1 end
                end
            end
            curAch = nil
        elseif key == "item" then
            if v and v ~= "None" then items[v] = true; st.inv = st.inv + 1 end
        elseif key == "state" then
            finishEnv()
            pState = v
        elseif key == "act" then pAct = v
        elseif key == "env" then
            finishEnv()
            if v then
                curName = v
                curEnv = { state = pState or "", act = pAct, dropped = false, real = false }
                st.env = st.env + 1
            end
            pState, pAct = nil, nil
        elseif key == "drop" then
            if curEnv and v then curEnv.dropped = true end
        elseif key == "npc" then
            -- Uma entrada de inimigo: EventSpawnId, ..., ActorLocation, ..., LifeState.
            finishEnv()
            curNpc, npcLoc, curSpawn = v, nil, nil
        elseif key == "spawn" then
            -- Uma entrada de item solto: EventSpawnAlias, ActorLocation, ..., bGetStorage.
            finishEnv()
            curSpawn, curNpc = v, nil
        elseif key == "got" then
            if curSpawn and v and not got[curSpawn] then got[curSpawn] = true; st.got = st.got + 1 end
            curSpawn = nil
        elseif key == "life" then
            if curNpc and v then
                local old = npc[curNpc]
                -- O mesmo spawn em mais de um lugar do save: morto em qualquer um vale.
                if not old then st.npc = st.npc + 1 end
                if not old or v == 5 then npc[curNpc] = { life = v, loc = npcLoc or (old and old.loc) } end
            end
            curNpc, npcLoc = nil, nil
        elseif key == "loc" and curNpc and not curEnv then
            if v and (v[1] ~= 0 or v[2] ~= 0 or v[3] ~= 0) then npcLoc = v end
        elseif key == "loc" and curEnv then
            -- A posição é o primeiro ActorLocation depois de EnvAlias e StateInfoList.
            -- A entrada seguinte começa em EnvStateSlotTag.
            curEnv.real = v ~= nil and (v[1] ~= 0 or v[2] ~= 0 or v[3] ~= 0)
            if curEnv.real and curEnv.state ~= "Off" then curEnv.loc = v end
            finishEnv()
        end
    end
    finishEnv()
    pause()
    st.ms, st.longest = busy * 1000, longest * 1000
    st.events = #events
    return { items = items, ach = ach, env = env, npc = npc, got = got, stats = st }
end

-- Um save de verdade tem centenas de conquistas e de objetos; o resto é lixo ou meia gravação.
function M.valid(d, facts)
    if not d or #d < 100000 then return false end
    if not find(sub(d, 1, 16), "GVAS", 1, true) then return false end
    return facts.stats.ach > 100 and facts.stats.env > 100
end

-- Vigia o arquivo. opts: log, apply(facts), tickSeconds (de quanto em quanto tick() é chamado),
-- path (só para testes: outro arquivo).
-- tick() roda uma etapa por vez: uma olhada a cada PROBE_EVERY s ou, com uma leitura em
-- andamento, a próxima etapa da análise. Não toca em objetos do jogo.
function M.watcher(opts)
    local log = opts.log or print
    local probeTicks = math.max(1, math.floor(PROBE_EVERY / (opts.tickSeconds or 1) + 0.5))
    local w = { parsed = 0 }
    local path, why, warned = opts.path, nil, false
    local seenSize, seenTail = nil, nil   -- última olhada
    local doneSize, doneTail = nil, nil   -- conteúdo já lido
    local job, wait = nil, 0

    -- Dentro da corrotina, só Lua puro: as funções do UE4SS (print, ExecuteInGameThread, objetos
    -- do jogo...) falham numa corrotina criada pelo mod ("The lua state ... has no instance
    -- inside lua_instances", visto em 2026-12-06). Por isso validar, registrar e aplicar ficam
    -- em finish(), chamado por tick() fora da corrotina.
    local jobData = nil
    local function startJob(d)
        jobData = d
        job = coroutine.create(function() return M.parse(d, coroutine.yield) end)
    end

    local function finish(d, facts)
        -- O jogo segura o arquivo enquanto grava, então isto não é meia gravação: é um formato
        -- que o mod não conhece. Fica registrado e só tenta de novo quando o arquivo mudar.
        if not M.valid(d, facts) then
            log("save no disco: formato desconhecido (%d bytes, %d conquistas, %d objetos), ignorado",
                #d, facts.stats.ach, facts.stats.env)
            return
        end
        w.parsed = w.parsed + 1
        opts.apply(facts)
    end

    local function probe()
        if not path then
            path, why = M.path()
            if not path then
                if not warned then warned = true; log("save no disco: %s (fica a leitura em memória)", why) end
                return
            end
            log("save no disco: encontrado")
        end
        local size, tail = M.probe(path)
        if not size then return end                              -- o jogo está gravando
        if size == doneSize and tail == doneTail then return end -- nada novo
        if size ~= seenSize or tail ~= seenTail then              -- mudou: espera ficar igual
            seenSize, seenTail = size, tail
            return
        end
        local d = M.read(path)
        if not d or #d ~= size or d:sub(-TAIL) ~= tail then return end -- mudou de novo no meio
        doneSize, doneTail = size, tail
        startJob(d)
    end

    function w.tick()
        if job then
            local ok, res = coroutine.resume(job)
            if not ok then
                job, jobData = nil, nil
                log("save no disco: erro ao ler (%s)", tostring(res))
            elseif coroutine.status(job) == "dead" then
                local d = jobData
                job, jobData = nil, nil
                finish(d, res) -- a última etapa da análise só devolve o resultado
            end
            return
        end
        wait = wait - 1
        if wait > 0 then return end
        wait = probeTicks
        probe()
    end

    -- Olha de novo já no próximo tick (por exemplo, quando o jogo acabou de gravar).
    function w.poke() wait = 0 end
    function w.ok() return path ~= nil and w.parsed > 0 end
    return w
end

return M
