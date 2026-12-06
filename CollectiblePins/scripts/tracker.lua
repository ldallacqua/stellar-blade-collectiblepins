-- CollectiblePins tracker: sabe o que você já pegou, o que está indisponível agora e onde cada
-- objeto está de verdade.
--   * Lê o save: conquistas (Acquire_Item_* = item obtido, Ach_Album_Unlock_* = registro lido:
--     documento, pen drive, senha), inventário e o estado de cada objeto do mundo (aberto,
--     fechado, desligado, desativado) com a posição real dele. A fonte principal é o arquivo
--     no disco (savefile.lua → applySave); a leitura em memória (scanList) é só reserva.
--   * Ao vivo: intercepta as chamadas do jogo quando um item entra no inventário e quando um
--     objeto do mundo muda de estado.
--   * Guarda o que viu em out/collected.txt para não depender da memória: o save completo só
--     existe por alguns segundos depois de carregar, e depois o jogo o descarta.
--
-- Um marcador conta como pego (isDone) se qualquer uma destas valer:
--   1. tem registros (records) e todas as conquistas deles estão completas;
--   2. o objeto já soltou a recompensa (bDropedReward no save) ou entrou, ao vivo, num dos
--      estados de "pego" (m.states) ou num estado com "open"/"complete" no nome;
--   3. o estado atual do objeto é um dos m.states (caixa Open, restos de anjo On, NieR GetCan);
--   4. tem itens únicos e você já tem todos (no inventário, pela conquista ou ao vivo);
--   5. item solto (pickup): o save diz que o ponto de spawn já foi pego (bGetStorage), ou o
--      item entrou no inventário com você a menos de ~15 m dele;
--   6. item carregado por inimigo (m.npcs): o save diz que o spawn morreu (LifeState 5), ou a
--      conquista Kill_Character_* do chefe (m.ach) está completa;
--   7. m.ach (conquista que marca como pego: chefe derrotado, foto tirada) está completa.
-- Indisponível (isBlocked, contado mas escondido):
--   * o save diz que o objeto está desativado (EnvActivate = Disable: missão ainda não chegou
--     lá, evento desligado);
--   * o objeto está Off e não começa Off, ou é uma recompensa de ação (m.reward) ainda Off;
--   * falta a conquista m.need (desafio de foto sem o pedido aceito).
local M = {}

local PC = "/Script/SB.SBNetworkPlayerController"
local ESB_OBJECT_DISABLE = 2 -- ESBObjectState: None 0, Enable 1, Disable 2 (devcmds/probe_enum.lua)
local PICKUP_RADIUS = 1500   -- 15 m em unidades do jogo

local obtained, achDone, opened, envState, disabled = {}, {}, {}, {}, {}
-- Pego ao vivo, provável (live.lua): vale só nesta sessão, não vai para o arquivo. O save do jogo
-- confirma quando ele gravar; se o jogo fechar antes de gravar, o item volta (no jogo também).
local liveDone, liveItems = {}, {}
local LIVE_RADIUS = 10 -- m: mudança de estado com você a até isso conta como você pegou
local LIVE_CATS = { document = true, memory = true, passcode = true, can = true }
local log, outDir, fileName = print, ".\\", "collected.txt"
local markersById = {} -- id -> marcador
local byName = {}      -- qualquer nome do objeto (id + m.names) -> { marcadores }
local wantAch = {}     -- conquistas usadas por algum marcador -> { marcadores }
local pickupBy = {}    -- alias do item solto -> { marcadores }
local npcBy = {}       -- EventSpawnId do inimigo -> { marcadores }
local NPC_DEAD = 5     -- LifeState no save (ZoneNpcStorageList): 1 vivo, 5 morto
local dirty = false
-- Versão do que o tracker sabe: sobe a cada mudança (pego, estado, desativação, posição). A
-- bússola e os pins do mapa só refazem a lista do que falta quando ela muda; entre mudanças,
-- não perguntam nada por marcador.
local version = 0
local function changed() dirty = true; version = version + 1 end
local EMPTY = {}
local getPc = function() return nil end

local function str(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and s then return s end
    ok, s = pcall(function() return v:get():ToString() end)
    if ok and s then return s end
    return tostring(v)
end

local function has(list, v)
    if not list then return false end
    for i = 1, #list do if list[i] == v then return true end end
    return false
end

-- Persistência ----------------------------------------------------------------
-- Linhas de out/collected.txt:
--   I <item>  A <conquista>  E <objeto aberto>  S <objeto> <estado>  D <objeto desativado>
--   P <objeto> x y z (posição real vinda do save, válida a partir de V 2)

local function persist()
    if not dirty then return end
    local lines = {}
    for a in pairs(obtained) do lines[#lines + 1] = "I " .. a end
    for a in pairs(achDone) do lines[#lines + 1] = "A " .. a end
    for e in pairs(opened) do lines[#lines + 1] = "E " .. e end
    for e, s in pairs(envState) do lines[#lines + 1] = "S " .. e .. " " .. s end
    for e in pairs(disabled) do lines[#lines + 1] = "D " .. e end
    for e, m in pairs(markersById) do
        if m.fromSave then lines[#lines + 1] = string.format("P %s %.0f %.0f %.0f", e, m.x, m.y, m.z) end
    end
    table.sort(lines)
    local f = io.open(outDir .. fileName, "w")
    if f then f:write("V 2\n", table.concat(lines, "\n"), "\n"); f:close(); dirty = false end
end

local function loadPersisted()
    local f = io.open(outDir .. fileName, "r")
    if not f then return end
    local currentPositions = false
    for line in f:lines() do
        local k, v = line:match("^(%a) (.+)$")
        if k == "V" then currentPositions = v == "2"
        elseif k == "I" then obtained[v] = true
        elseif k == "A" then if wantAch[v] then achDone[v] = true end
        elseif k == "E" then opened[v] = true
        elseif k == "D" then if markersById[v] then disabled[v] = true end
        elseif k == "S" then
            local e, s = v:match("^(%S+) (%S+)$")
            if e and markersById[e] then envState[e] = s end
        elseif k == "P" then
            if currentPositions then
                local e, x, y, z = v:match("^(%S+) (%S+) (%S+) (%S+)$")
                local m = e and markersById[e]
                x, y, z = tonumber(x), tonumber(y), tonumber(z)
                if m and not m.vending and x and y and z then m.x, m.y, m.z, m.fromSave = x, y, z, true; version = version + 1 end
            else
                -- O formato anterior associava a posição do save com o objeto seguinte.
                changed()
            end
        end
    end
    f:close()
end

-- Fatos -------------------------------------------------------------------------

local function playerLocation()
    local p = getPc()
    local pawn = p and p.Pawn
    if not (pawn and pawn:IsValid()) then return nil end
    return pawn:K2_GetActorLocation()
end

function M.markEnv(id, tag)
    if opened[id] then return end
    opened[id] = true
    changed()
    if tag ~= "save" then log("objeto pego/aberto: %s (%s)", id, tag) end
end

function M.markAch(ach, source)
    if achDone[ach] or not wantAch[ach] then return end
    achDone[ach] = true
    changed()
    if source ~= "save" then log("registro lido: %s (%s)", ach, source) end
end

-- Item solto no chão: o mesmo item pode existir em vários lugares, então só vale o marcador
-- perto de você quando o item entrou no inventário.
local function checkPickup(alias)
    local list = pickupBy[alias]
    if not list then return end
    local ok, l = pcall(playerLocation)
    if not (ok and l) then return end
    for _, m in ipairs(list) do
        if m.x and not opened[m.id] then
            local dx, dy, dz = m.x - l.X, m.y - l.Y, m.z - l.Z
            if dx * dx + dy * dy + dz * dz <= PICKUP_RADIUS * PICKUP_RADIUS then M.markEnv(m.id, "item solto " .. alias) end
        end
    end
end

-- A interação da lata dá uma confirmação local antes da próxima gravação do jogo.
function M.markLiveItem(alias)
    if M.has(alias) then return end
    liveItems[alias] = true
    version = version + 1
    log("item pego ao vivo: %s (vale até o jogo gravar)", alias)
end

function M.markItem(alias, source)
    if alias == "" or alias == "None" then return end
    if source ~= "save" then checkPickup(alias) end
    if obtained[alias] then return end
    obtained[alias] = true
    changed()
    if source ~= "save" then log("item obtido: %s (%s)", alias, source) end
end

local function setEnvState(id, s)
    if envState[id] ~= s then envState[id] = s; changed() end
end

-- Mudança de estado ao vivo de um objeto (qualquer nome que ele tenha).
function M.envChanged(name, tag)
    local list = byName[name]
    if not list then return end
    log("objeto mudou de estado: %s -> %s", name, tag)
    local t = tag:lower()
    for _, m in ipairs(list) do
        setEnvState(m.id, tag)
        -- Se mudou de estado, está ativo (a ativação não tem gancho próprio).
        if disabled[m.id] then disabled[m.id] = nil; changed() end
        if has(m.states, tag) or t:find("open") or t:find("complete") then
            M.markEnv(m.id, tag)
            if m.records then for _, r in ipairs(m.records) do M.markAch(r.ach, "ao vivo") end end
        end
    end
end

-- Mudança de estado vista ao vivo por live.lua (leitura do estado do objeto no mundo).
-- Estado que é de "pego" (m.states, ou com open/complete): vale para sempre. Outra mudança num
-- registro ou lata a até LIVE_RADIUS de você: pego nesta sessão (liveDone).
function M.liveChange(name, old, new, dist)
    local list = byName[name]
    if not list then return end
    log("objeto mudou (ao vivo): %s %s -> %s (%.0f m)", name, old, new, dist)
    local t = new:lower()
    for _, m in ipairs(list) do
        setEnvState(m.id, new)
        if disabled[m.id] then disabled[m.id] = nil; changed() end
        if has(m.states, new) or t:find("open") or t:find("complete") then
            M.markEnv(m.id, new)
            if m.records then for _, r in ipairs(m.records) do M.markAch(r.ach, "ao vivo") end end
        elseif dist <= LIVE_RADIUS and LIVE_CATS[m.cat] and not M.isDone(m) then
            liveDone[m.id] = true
            version = version + 1
            log("pego ao vivo: %s (vale até o jogo gravar)", m.id)
        end
    end
end

function M.markersFor(name) return byName[name] end
function M.version() return version end
-- Para quem muda um marcador por fora (live.lua dá posição à máquina de latas).
function M.touch() version = version + 1 end
function M.envStateOf(id) return envState[id] end

-- Consultas ---------------------------------------------------------------------

function M.has(alias) return obtained[alias] == true or liveItems[alias] == true end
function M.hasAch(ach) return ach ~= nil and achDone[ach] == true end

function M.isDone(m)
    if liveDone[m.id] then return true end
    local recs = m.records
    if recs and #recs > 0 then
        local all = true
        for i = 1, #recs do if not achDone[recs[i].ach] then all = false; break end end
        if all then return true end
    end
    if opened[m.id] then return true end
    if m.ach and achDone[m.ach] then return true end
    local st = envState[m.id]
    if st and has(m.states, st) then return true end
    -- Itens únicos: ter todos encerra o marcador. Itens empilháveis (núcleos, moeda NieR) não
    -- dizem nada sobre um lugar. O banco antigo (outfit_db) não tem "unique": conta como único.
    local n = 0
    for _, it in ipairs(m.items or EMPTY) do
        if it.unique ~= false then
            n = n + 1
            local eq = it.equip
            if not (M.has(it.alias) or (eq and eq ~= "" and eq ~= "None" and M.has(eq))) then return false end
        end
    end
    return n > 0
end

function M.isBlocked(m)
    -- A lata da máquina fica desativada até sair. A interação já está disponível na máquina.
    if m.vending then return false end
    if disabled[m.id] then return true end
    if m.need and m.need ~= "" and not achDone[m.need] then return true end
    return envState[m.id] == "Off" and (m.init ~= "Off" or m.reward == true)
end
M.isOff = M.isBlocked -- nome antigo

-- Save em memória -----------------------------------------------------------------

-- O PlayerController aponta para o save enquanto carrega (CurrentLoadContext) ou grava
-- (CurrentSaveContext) e zera o ponteiro ao terminar. Só olhar o ponteiro é barato e seguro;
-- ler o conteúdo enquanto o jogo mexe nele derruba o jogo.
function M.contextSaves(p)
    p = p or getPc()
    if not p then return {} end
    local list = {}
    for _, field in ipairs({ "CurrentSaveContext", "CurrentLoadContext" }) do
        local ok, sg = pcall(function() return p[field].SaveGameData end)
        if ok and sg and sg:IsValid() then list[#list + 1] = sg end
    end
    return list
end

local CTX_FIELDS = { "CurrentSaveContext", "CurrentLoadContext" }
local function ctxSave(p, field) return p[field].SaveGameData end

-- O jogo está carregando ou gravando agora? Igual a #contextSaves(p) > 0, sem lixo.
function M.saveBusy(p)
    for i = 1, 2 do
        local ok, sg = pcall(ctxSave, p, CTX_FIELDS[i])
        if ok and sg and sg:IsValid() then return true end
    end
    return false
end

local function scanOne(sg)
    local c = { item = 0, alb = 0, inv = 0, env = 0, seen = 0, open = 0, off = 0 }
    pcall(function()
        sg.SBAchievement.AchievementList:ForEach(function(_, e)
            local a = e:get()
            local alias = str(a.AchievementAlias)
            local done = nil
            pcall(function() done = a.bCompleted end)
            local item = alias:match("^Acquire_Item_(.+)$")
            if item then
                -- Se não der para ler bCompleted, vale o comportamento antigo (conta como obtido).
                if done ~= false then M.markItem(item, "save"); c.item = c.item + 1 end
            elseif done == true and wantAch[alias] then
                M.markAch(alias, "save"); c.alb = c.alb + 1
            end
        end)
    end)
    pcall(function()
        sg.DataMap_SBItem:ForEach(function(_, v)
            v:get().Inventory:ForEach(function(_, it)
                M.markItem(str(it:get().ItemAlias), "save"); c.inv = c.inv + 1
            end)
        end)
    end)
    pcall(function()
        sg.DataMap_SBEnv:ForEach(function(_, v)
            v:get().ZoneContainerList:ForEach(function(_, zc)
                zc:get().ZoneEnvStorageList:ForEach(function(_, es)
                    c.env = c.env + 1
                    local e = es:get()
                    local list = byName[str(e.EnvAlias)]
                    if list then
                        c.seen = c.seen + 1
                        local stateTag = str(e.EnvStateSlotTag)
                        local dropped = false
                        pcall(function()
                            e.StateInfoList:ForEach(function(_, si)
                                if si:get().bDropedReward then dropped = true end
                            end)
                        end)
                        local act = nil
                        pcall(function() act = e.EnvActivate end)
                        local isOff = type(act) == "number" and act == ESB_OBJECT_DISABLE
                        -- Posição real do objeto; objetos desligados ficam guardados fora do mapa.
                        local l = nil
                        if stateTag ~= "Off" then pcall(function() l = e.ActorLocation end) end
                        for _, m in ipairs(list) do
                            setEnvState(m.id, stateTag)
                            if dropped then c.open = c.open + 1; M.markEnv(m.id, "save") end
                            if type(act) == "number" and (disabled[m.id] == true) ~= isOff then
                                disabled[m.id] = isOff or nil; changed()
                            end
                            if isOff then c.off = c.off + 1 end
                            if l and not m.vending and (l.X ~= 0 or l.Y ~= 0 or l.Z ~= 0) then
                                m.x, m.y, m.z, m.fromSave = l.X, l.Y, l.Z, true
                                changed()
                            end
                        end
                    end
                end)
            end)
        end)
    end)
    return string.format("item=%d reg=%d inv=%d env=%d marcadores=%d abertos=%d desativados=%d",
        c.item, c.alb, c.inv, c.env, c.seen, c.open, c.off), c.env
end

local function countFacts()
    local n = 0
    for _ in pairs(obtained) do n = n + 1 end
    for _ in pairs(achDone) do n = n + 1 end
    return n
end

-- Lê os saves da lista. Devolve quantos fatos novos (itens + registros) marcou, um resumo e se
-- algum deles era o save completo (o do menu principal é um esboço com poucos objetos).
function M.scanList(list)
    local before = countFacts()
    local t0 = os.clock()
    local report, full = {}, false
    for _, sg in ipairs(list) do
        if sg:IsValid() then
            local r, nEnv = scanOne(sg)
            if nEnv > 100 then full = true end
            report[#report + 1] = sg:GetFName():ToString() .. " " .. r
        end
    end
    persist()
    return countFacts() - before, string.format("%s; %.0f ms", table.concat(report, "; "), (os.clock() - t0) * 1000), full
end

-- Save no disco ---------------------------------------------------------------------

-- Fatos lidos do arquivo do save por savefile.lua (mesmas regras de scanOne). Itens, registros
-- e objetos abertos só se acrescentam (o que foi pego ao vivo e ainda não gravado continua);
-- estado, desativação e posição dos objetos seguem o save.
function M.applySave(facts)
    local before = countFacts()
    local c = { item = 0, alb = 0, seen = 0, open = 0, off = 0 }
    for a in pairs(facts.items) do M.markItem(a, "save"); c.item = c.item + 1 end
    for a in pairs(facts.ach) do
        if wantAch[a] then M.markAch(a, "save"); c.alb = c.alb + 1 end
    end
    for name, e in pairs(facts.env) do
        local list = byName[name]
        if list then
            c.seen = c.seen + 1
            local isOff = e.act == "ESBObject_Disable" or e.act == ESB_OBJECT_DISABLE
            for _, m in ipairs(list) do
                if e.state ~= "" then setEnvState(m.id, e.state) end
                if e.dropped then c.open = c.open + 1; M.markEnv(m.id, "save") end
                if e.act ~= nil and (disabled[m.id] == true) ~= isOff then
                    disabled[m.id] = isOff or nil; changed()
                end
                if isOff then c.off = c.off + 1 end
                local l = e.loc
                if l and not m.vending and (m.x ~= l[1] or m.y ~= l[2] or m.z ~= l[3] or not m.fromSave) then
                    m.x, m.y, m.z, m.fromSave = l[1], l[2], l[3], true
                    changed()
                end
            end
        end
    end
    -- Itens soltos: o save guarda, por ponto de spawn, se já foi pego.
    for name in pairs(facts.got or {}) do
        local list = byName[name]
        if list then
            for _, m in ipairs(list) do
                if m.pickup then c.seen = c.seen + 1; c.open = c.open + 1; M.markEnv(m.id, "save") end
            end
        end
    end
    -- Inimigos: morto = pego. Sem posição nas tabelas (masmorras sem a lista de spawns), vale a do save.
    for id, n in pairs(facts.npc or {}) do
        local list = npcBy[id]
        if list then
            c.seen = c.seen + 1
            for _, m in ipairs(list) do
                if n.life == NPC_DEAD then c.open = c.open + 1; M.markEnv(m.id, "save") end
                local l = n.loc
                if l and not m.x then m.x, m.y, m.z, m.fromSave = l[1], l[2], l[3], true; changed() end
            end
        end
    end
    persist()
    local s = facts.stats or {}
    return countFacts() - before, string.format(
        "item=%d reg=%d env=%d inimigos=%d marcadores=%d abertos=%d desativados=%d; análise %.0f ms",
        c.item, c.alb, s.env or 0, s.npc or 0, c.seen, c.open, c.off, s.ms or 0)
end

-- Instalação ----------------------------------------------------------------------

local function index(markers)
    local function add(t, k, m)
        if not k or k == "" then return end
        local l = t[k]
        if not l then l = {}; t[k] = l end
        l[#l + 1] = m
    end
    for _, m in ipairs(markers) do
        markersById[m.id] = m
        add(byName, m.id, m)
        for _, n in ipairs(m.names or {}) do if n ~= m.id then add(byName, n, m) end end
        for _, r in ipairs(m.records or {}) do add(wantAch, r.ach, m) end
        if m.pickup then add(pickupBy, m.pickup, m) end
        for _, id in ipairs(m.npcs or {}) do add(npcBy, id, m) end
        if m.ach and m.ach ~= "" then add(wantAch, m.ach, m) end
        if m.need and m.need ~= "" then add(wantAch, m.need, m) end
    end
end

-- Estado sem ganchos (também usado para testar as regras pelo canal de desenvolvimento).
function M.init(opts)
    log, outDir = opts.log or log, opts.outDir or outDir
    fileName = opts.file or fileName
    if opts.getPc then getPc = opts.getPc end
    index(opts.markers)
    loadPersisted()
end

-- Os dois ganchos abaixo registram sem erro, mas nunca dispararam em jogo (espião
-- devcmds/spy_rpcs.lua, 2026-12-06: nem pegando um documento). Ficam por garantia; quem percebe
-- ao vivo é live.lua, e o save no disco confirma.
function M.install(opts)
    M.init(opts)
    local okA, errA = pcall(function()
        RegisterHook(PC .. ":ServerRequest_ItemBucketItemAdd", function(ctx, inType, guid, alias)
            pcall(function() M.markItem(str(alias:get()), "ao vivo") end)
        end)
    end)
    local okE, errE = pcall(function()
        RegisterHook(PC .. ":ServerRequest_ZoneEnvChangeState", function(ctx, guid, envName, stateTag)
            pcall(function() M.envChanged(str(envName:get()), str(stateTag:get())) end)
        end)
    end)
    log("hooks: item=%s env=%s", okA and "ok" or tostring(errA), okE and "ok" or tostring(errE))

    local perf = opts.perf
    LoopAsync(5000, function() if perf then perf.run("async:persist", persist) else pcall(persist) end return false end)
end

-- Para testes: o que o tracker sabe agora.
function M.stats()
    local n = { items = 0, ach = 0, opened = 0, states = 0, disabled = 0, live = 0 }
    for _ in pairs(liveDone) do n.live = n.live + 1 end
    for _ in pairs(obtained) do n.items = n.items + 1 end
    for _ in pairs(achDone) do n.ach = n.ach + 1 end
    for _ in pairs(opened) do n.opened = n.opened + 1 end
    for _ in pairs(envState) do n.states = n.states + 1 end
    for _ in pairs(disabled) do n.disabled = n.disabled + 1 end
    return n
end

return M
