-- Exporta campos das tabelas de inimigos e recompensas, uma coluna por chamada.
-- Só usa tabelas já carregadas; escreve os dados brutos em out para análise local.
if not current.worldAlias or current.worldAlias == "LobbyWorld" or #tracker.contextSaves() > 0 then
    out("Aguardando um mundo aberto e livre")
    return
end
local lib = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
if not (lib and lib:IsValid()) then out("Biblioteca indisponível"); return end
local tables = {
    {"EventSpawnTable", {"ID", "SpawnPointName", "InitActivate", "CharacterAlias", "Zone", "SpawnType",
        "SpawnGroupRuleAlias", "SaveType", "RewardGroup", "RewardSpawnBucketType", "RewardOverrideSaveType",
        "EventOnDead", "CheckAchievements"}},
    {"CharacterTable", {"ID", "Rank", "Type", "Name", "RewardGroupAlias", "RewardSpawnBucketType", "RewardOverrideSaveType"}},
    {"SpawnGroupRuleTable", {"ZoneAlias", "SpawnGroupRuleAlias", "SubGroup", "SubGroupSelectItemCnt", "EventSpawnArray"}},
}
local world = current.worldAlias
local function value(v)
    if type(v) == "string" then return v end
    local ok, name = pcall(function() return v:ToString() end)
    if ok then return name end
    return v:get():ToString()
end
local function strings(col)
    local result = {}
    if type(col) == "table" then
        for _, v in ipairs(col) do result[#result+1] = value(v) end
    else
        col:ForEach(function(_, v) result[#result+1] = value(v:get()) end)
    end
    return result
end
local tableIndex, job, queued, stopped = 1, nil, false, false
local report = {}
local function saveReport()
    writeFile("enemy_tables_report.txt", table.concat(report, "\n") .. "\n")
end
local function step()
    if current.worldAlias ~= world then stopped = true; report[#report+1] = "Mundo mudou"; saveReport(); return end
    if #tracker.contextSaves() > 0 then return end
    if not job then
        local t = tables[tableIndex]
        if not t then stopped = true; saveReport(); return end
        tableIndex = tableIndex + 1
        local name = t[1]
        local dt = StaticFindObject("/Game/Local/Data/" .. name .. "." .. name)
        if not (dt and dt:IsValid()) then report[#report+1] = name .. ": não carregada"; return end
        local fields = {}
        local struct = dt.RowStruct
        while struct and struct:IsValid() do
            struct:ForEachProperty(function(p) fields[p:GetFName():ToString()] = true end)
            struct = struct:GetSuperStruct()
        end
        local cols = {}
        for _, col in ipairs(t[2]) do
            if fields[col] then cols[#cols+1] = col end
        end
        local rows = {}
        lib:GetDataTableRowNames(dt, rows)
        job = {name=name, dt=dt, rows=strings(rows), cols=cols, col=1, data={}}
        return
    end
    local j = job
    local col = j.cols[j.col]
    if col then
        if not j.dt:IsValid() then error("tabela descarregada") end
        local values = strings(lib:GetDataTableColumnAsString(j.dt, FName(col)))
        if #values == #j.rows + 1 and values[1] == col then table.remove(values, 1) end
        if #values ~= #j.rows then error("contagem inesperada em " .. j.name .. "." .. col) end
        j.data[j.col], j.col = values, j.col + 1
    else
        local outRows = { table.concat(j.cols, "\t") }
        for i = 1, #j.rows do
            local cells = {}
            for c = 1, #j.cols do cells[c] = j.data[c][i]:gsub("[\t\r\n]", " ") end
            outRows[#outRows+1] = table.concat(cells, "\t")
        end
        writeFile("tbl_"..j.name..".tsv", table.concat(outRows, "\n") .. "\n")
        writeFile("rows_"..j.name..".txt", table.concat(j.rows, "\n") .. "\n")
        report[#report+1] = string.format("%s: %d linhas, %d colunas", j.name, #j.rows, #j.cols)
        job = nil
    end
end
LoopAsync(250, function()
    if stopped then return true end
    if not queued then
        queued = true
        ExecuteInGameThread(function()
            local ok, err = pcall(step)
            if not ok then stopped = true; report[#report+1] = tostring(err); saveReport() end
            queued = false
        end)
    end
    return false
end)
out("Leitura das tabelas iniciada, uma coluna por chamada")
