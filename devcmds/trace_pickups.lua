-- Diagnóstico temporário de coletas em Xion. Reexecute para encerrar antes do limite de 6 min.
-- Só lê os campos conhecidos de SBZoneEnvActor. Registra mudanças mesmo fora do raio do live.lua.
local active = _G.COLLECTIBLEPINS_PICKUP_TRACE
if active then
    active("encerrado pelo comando")
    out("Rastreio encerrado")
    return
end

local pc = getPc()
if current.worldAlias ~= "Xion" or not (pc and pc:IsValid()) or #tracker.contextSaves() > 0 then
    out("Abra Xion e espere o jogo terminar de carregar ou gravar")
    return
end
local world = pc:GetWorld()
local pawn = pc.Pawn
if not (world and world:IsValid() and pawn and pawn:IsValid()) then
    out("Esperando a personagem em Xion")
    return
end
local worldAddress = world:GetAddress()
local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local cls = StaticFindObject("/Script/SB.SBZoneEnvActor")
if not (gs and gs:IsValid() and cls and cls:IsValid()) then
    out("Classe de objetos do mundo indisponível")
    return
end

local want = {}
for _, m in ipairs(shared.currentMarkers() or {}) do
    if m.cat == "box" or m.id == "Xion_10_EnvS_103" or m.id == "Xion_10_EnvS_048" or m.id == "Xion_10_EnvS_132" then
        want[m.id] = m
        for _, alias in ipairs(m.names or {}) do want[alias] = m end
    end
end

local started = os.time()
local file = os.date("pickup_trace_%Y%m%d_%H%M%S.tsv")
if not writeFile(file, "segundos\talias\tmarcador\tcategoria\tref\tIsValid\tStateTagName\tmetros\tevento\n") then
    out("Não foi possível criar", file)
    return
end

local tracked, found = {}, {}
local pending, cursor, nextScan = nil, 1, started
local ref, queued, stopped = 0, false, false
local clockStart = os.clock()

local function stop(reason)
    stopped = true
    _G.COLLECTIBLEPINS_PICKUP_TRACE = nil
    writeFile(file, "# " .. reason .. "\n", "a")
end
_G.COLLECTIBLEPINS_PICKUP_TRACE = stop

local function sample()
    if current.worldAlias ~= "Xion" or not pc:IsValid() then
        stop("saiu de Xion")
        return
    end
    local nowWorld = pc:GetWorld()
    if not (nowWorld and nowWorld:IsValid() and nowWorld:GetAddress() == worldAddress) then
        stop("mudou de mundo")
        return
    end
    local player = pc.Pawn
    if not (player and player:IsValid()) then return end

    local rows = {}
    local playerPos
    local function row(alias, m, id, valid, state, pos, event)
        local distance = ""
        if pos then
            playerPos = playerPos or player:K2_GetActorLocation()
            local dx, dy, dz = pos.X - playerPos.X, pos.Y - playerPos.Y, pos.Z - playerPos.Z
            distance = string.format("%.1f", math.sqrt(dx * dx + dy * dy + dz * dz) / 100)
        end
        rows[#rows + 1] = string.format("%.3f\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s",
            os.clock() - clockStart, alias, m.id, m.cat, id, valid, state or "", distance, event)
    end

    -- Descobre atores em lotes, mas amostra todos os alvos descobertos a cada chamada.
    local now = os.time()
    if not pending and now >= nextScan then
        pending, cursor, nextScan = {}, 1, now + 2
        gs:GetAllActorsOfClass(pc, cls, pending)
    end
    if pending then
        local last = math.min(#pending, cursor + 19)
        for i = cursor, last do
            local a = pending[i]:get()
            if a and a:IsValid() then
                local alias = a.EnvSpawnAlias:ToString()
                local marker = want[alias]
                if marker then
                    local addr = a:GetAddress()
                    found[alias] = true
                    if not tracked[addr] then
                        ref = ref + 1
                        tracked[addr] = { actor = a, alias = alias, marker = marker, ref = tostring(ref) }
                    end
                end
            end
        end
        cursor = last + 1
        if cursor > #pending then
            pending = nil
            for alias, m in pairs(want) do
                if found[alias] == nil then
                    row(alias, m, "", "", "", nil, "ausente na primeira busca")
                    found[alias] = false
                end
            end
        end
    end

    for addr, e in pairs(tracked) do
        if not e.actor:IsValid() then
            row(e.alias, e.marker, e.ref, "false", nil, e.pos, "invalidado")
            tracked[addr] = nil
        else
            local state = e.actor.StateTagName:ToString()
            if state ~= e.state then
                local pos = e.actor:K2_GetActorLocation()
                e.pos = { X = pos.X, Y = pos.Y, Z = pos.Z }
                row(e.alias, e.marker, e.ref, "true", state, e.pos, e.state and "mudou" or "encontrado")
                e.state = state
            end
        end
    end

    if #rows > 0 and not writeFile(file, table.concat(rows, "\n") .. "\n", "a") then
        stop("erro ao gravar o rastreio")
    end
end

LoopAsync(33, function()
    if stopped then return true end
    if os.time() - started >= 360 then
        stop("limite de 6 minutos")
        return true
    end
    if not queued then
        queued = true
        ExecuteInGameThread(function()
            if not stopped then
                local ok = pcall(sample)
                if not ok then stop("falha na leitura de um alvo") end
            end
            queued = false
        end)
    end
    return false
end)

out("Rastreio ativo por até 6 minutos em", file)
