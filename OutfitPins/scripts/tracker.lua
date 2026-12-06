-- OutfitPins tracker: sabe quais itens você já tem, quais caixas já abriu e onde elas estão.
--   * Lê o save que o jogo mantém em memória: conquistas Acquire_Item_*, inventário e o
--     estado de cada objeto do mundo (aberta, fechada, desligada) com a posição real dele.
--   * Ao vivo: intercepta as chamadas do jogo quando um item entra no inventário e quando
--     um objeto do mundo muda de estado.
--   * Guarda o que viu em out/collected.txt (itens, caixas abertas, estado e posição de cada
--     caixa) para não depender da memória: o save completo só existe por alguns segundos
--     depois de carregar, e depois o jogo o descarta.
local M = {}

local PC = "/Script/SB.SBNetworkPlayerController"
local obtained, opened, envState = {}, {}, {}
local log, outDir = print, ".\\"
local markersById = {}
local dirty = false

local function str(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and s then return s end
    ok, s = pcall(function() return v:get():ToString() end)
    if ok and s then return s end
    return tostring(v)
end

local function persist()
    if not dirty then return end
    local lines = {}
    for a in pairs(obtained) do lines[#lines + 1] = "I " .. a end
    for e in pairs(opened) do lines[#lines + 1] = "E " .. e end
    for e, s in pairs(envState) do lines[#lines + 1] = "S " .. e .. " " .. s end
    for e, m in pairs(markersById) do
        if m.fromSave then lines[#lines + 1] = string.format("P %s %.0f %.0f %.0f", e, m.x, m.y, m.z) end
    end
    table.sort(lines)
    local f = io.open(outDir .. "collected.txt", "w")
    if f then f:write(table.concat(lines, "\n") .. "\n"); f:close(); dirty = false end
end

local function loadPersisted()
    local f = io.open(outDir .. "collected.txt", "r")
    if not f then return end
    for line in f:lines() do
        local k, v = line:match("^(%a) (.+)$")
        if k == "I" then obtained[v] = true elseif k == "E" then opened[v] = true
        elseif k == "S" then
            local e, s = v:match("^(%S+) (%S+)$")
            if e and markersById[e] then envState[e] = s end
        elseif k == "P" then
            local e, x, y, z = v:match("^(%S+) (%S+) (%S+) (%S+)$")
            local m = e and markersById[e]
            if m and tonumber(x) then m.x, m.y, m.z, m.fromSave = tonumber(x), tonumber(y), tonumber(z), true end
        end
    end
    f:close()
end

function M.markItem(alias, source)
    if alias == "" or alias == "None" or obtained[alias] then return end
    obtained[alias] = true
    dirty = true
    if source ~= "save" then log("item obtido: %s (%s)", alias, source) end
end

function M.markEnv(id, tag)
    if opened[id] then return end
    opened[id] = true
    dirty = true
    if tag ~= "save" then log("caixa aberta: %s (%s)", id, tag) end
end

function M.has(alias) return alias ~= nil and obtained[alias] == true end

function M.isDone(m)
    if opened[m.id] then return true end
    for _, it in ipairs(m.items) do
        local got = obtained[it.alias] or (it.equip ~= "" and it.equip ~= "None" and obtained[it.equip])
        if not got then return false end
    end
    return true
end

-- "Off" no save: a caixa não está disponível agora (evento desligado ou ainda não ativada).
function M.isOff(m) return envState[m.id] == "Off" end

-- O PlayerController aponta para o save enquanto carrega (CurrentLoadContext) ou grava
-- (CurrentSaveContext) e zera o ponteiro ao terminar. Só olhar o ponteiro é barato e seguro;
-- quem chama guarda o objeto e lê o conteúdo depois, quando o mapa já estiver pronto.
local getPc = function() return nil end

function M.contextSaves()
    local p = getPc()
    if not p then return {} end
    local list = {}
    for _, field in ipairs({ "CurrentSaveContext", "CurrentLoadContext" }) do
        local ok, sg = pcall(function() return p[field].SaveGameData end)
        if ok and sg and sg:IsValid() then list[#list + 1] = sg end
    end
    return list
end

local function setEnvState(alias, s)
    if envState[alias] ~= s then envState[alias] = s; dirty = true end
end

local function scanOne(sg)
    local nAch, nInv, nEnv, nSeen, nOpen = 0, 0, 0, 0, 0
    pcall(function()
        sg.SBAchievement.AchievementList:ForEach(function(_, e)
            local alias = str(e:get().AchievementAlias)
            local item = alias:match("^Acquire_Item_(.+)$")
            if item then M.markItem(item, "save"); nAch = nAch + 1 end
        end)
    end)
    pcall(function()
        sg.DataMap_SBItem:ForEach(function(_, v)
            v:get().Inventory:ForEach(function(_, it)
                M.markItem(str(it:get().ItemAlias), "save"); nInv = nInv + 1
            end)
        end)
    end)
    pcall(function()
        sg.DataMap_SBEnv:ForEach(function(_, v)
            v:get().ZoneContainerList:ForEach(function(_, zc)
                zc:get().ZoneEnvStorageList:ForEach(function(_, es)
                    nEnv = nEnv + 1
                    local e = es:get()
                    local alias = str(e.EnvAlias)
                    local m = markersById[alias]
                    if m then
                        nSeen = nSeen + 1
                        local stateTag = str(e.EnvStateSlotTag)
                        setEnvState(alias, stateTag)
                        local dropped = false
                        e.StateInfoList:ForEach(function(_, si)
                            if si:get().bDropedReward then dropped = true end
                        end)
                        if dropped then nOpen = nOpen + 1; M.markEnv(alias, "save") end
                        -- Posição real do objeto no mundo; caixas desligadas ficam guardadas
                        -- fora do mapa, então não servem de referência.
                        local l = e.ActorLocation
                        if stateTag ~= "Off" and (l.X ~= 0 or l.Y ~= 0 or l.Z ~= 0) then
                            m.x, m.y, m.z, m.fromSave = l.X, l.Y, l.Z, true
                            dirty = true
                        end
                    end
                end)
            end)
        end)
    end)
    return string.format("ach=%d inv=%d env=%d roupa=%d aberta=%d", nAch, nInv, nEnv, nSeen, nOpen), nEnv
end

-- Lê os saves da lista. Devolve quantos itens novos marcou, um resumo e se algum deles era
-- o save completo (o do menu principal é um esboço com poucos objetos).
function M.scanList(list)
    local before = 0
    for _ in pairs(obtained) do before = before + 1 end
    local t0 = os.clock()
    local report, full = {}, false
    for _, sg in ipairs(list) do
        if sg:IsValid() then
            local r, nEnv = scanOne(sg)
            if nEnv > 100 then full = true end
            report[#report + 1] = sg:GetFName():ToString() .. " " .. r
        end
    end
    local after = 0
    for _ in pairs(obtained) do after = after + 1 end
    persist()
    return after - before, string.format("%s; %.0f ms", table.concat(report, "; "), (os.clock() - t0) * 1000), full
end

function M.install(opts)
    log, outDir = opts.log, opts.outDir
    if opts.getPc then getPc = opts.getPc end
    for _, m in ipairs(opts.markers) do markersById[m.id] = m end
    loadPersisted()

    local okA, errA = pcall(function()
        RegisterHook(PC .. ":ServerRequest_ItemBucketItemAdd", function(ctx, inType, guid, alias)
            pcall(function() M.markItem(str(alias:get()), "ao vivo") end)
        end)
    end)
    local okE, errE = pcall(function()
        RegisterHook(PC .. ":ServerRequest_ZoneEnvChangeState", function(ctx, guid, envName, stateTag)
            pcall(function()
                local name, tag = str(envName:get()), str(stateTag:get())
                if markersById[name] then
                    setEnvState(name, tag)
                    log("caixa com roupa mudou de estado: %s -> %s", name, tag)
                    local t = tag:lower()
                    if t:find("open") or t:find("complete") then M.markEnv(name, tag) end
                end
            end)
        end)
    end)
    log("hooks: item=%s env=%s", okA and "ok" or tostring(errA), okE and "ok" or tostring(errE))

    LoopAsync(5000, function() pcall(persist) return false end)
end

return M
