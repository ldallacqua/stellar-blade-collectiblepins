-- Exporta DataTables do jogo para out/tbl_<nome>.tsv, coluna por coluna.
local lib = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
out("lib", lib ~= nil and lib:IsValid())

local function toStr(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" then
        local ok, s = pcall(function() return v:ToString() end)
        if ok and s then return s end
        ok, s = pcall(function() return v:get():ToString() end)
        if ok and s then return s end
    end
    return tostring(v)
end

local function arrToList(a)
    local l = {}
    if a == nil then return l end
    if type(a) == "table" then
        for _, v in ipairs(a) do l[#l + 1] = toStr(v) end
        return l
    end
    a:ForEach(function(_, e) l[#l + 1] = toStr(e:get()) end)
    return l
end

local function findTable(name)
    local path = "/Game/Local/Data/" .. name .. "." .. name
    local dt = StaticFindObject(path)
    if dt == nil or not dt:IsValid() then
        pcall(function() LoadAsset("/Game/Local/Data/" .. name) end)
        dt = StaticFindObject(path)
    end
    if dt == nil or not dt:IsValid() then return nil end
    return dt
end

local function columnNames(dt)
    local levels = {}
    local s = dt.RowStruct
    while s ~= nil and s:IsValid() do
        local names = {}
        s:ForEachProperty(function(p) names[#names + 1] = p:GetFName():ToString() end)
        table.insert(levels, 1, names)
        s = s:GetSuperStruct()
    end
    local all = {}
    for _, names in ipairs(levels) do for _, n in ipairs(names) do all[#all + 1] = n end end
    return all
end

local function clean(s)
    return (s:gsub("[\t\r\n]", " "))
end

local function dump(name)
    local dt = findTable(name)
    if not dt then out(name, "NAO ENCONTRADA") return end
    local cols = columnNames(dt)
    local data, nrows, header = {}, nil, nil
    for _, c in ipairs(cols) do
        local ok, r = pcall(function() return lib:GetDataTableColumnAsString(dt, FName(c)) end)
        if ok then
            local l = arrToList(r)
            data[c] = l
            nrows = nrows or #l
        else
            out(name, "coluna falhou", c, tostring(r))
        end
    end
    -- Linha 1 de cada coluna costuma ser o nome da coluna.
    local first = cols[1] and data[cols[1]] and data[cols[1]][1]
    local skip = (first == cols[1]) and 1 or 0
    local lines = { "RowIndex\t" .. table.concat(cols, "\t") }
    for i = 1 + skip, nrows or 0 do
        local row = { tostring(i - skip) }
        for _, c in ipairs(cols) do row[#row + 1] = clean((data[c] and data[c][i]) or "") end
        lines[#lines + 1] = table.concat(row, "\t")
    end
    writeFile("tbl_" .. name .. ".tsv", table.concat(lines, "\n") .. "\n")
    out(name, "colunas=" .. #cols, "linhas=" .. tostring((nrows or 0) - skip), "header=" .. tostring(skip == 1), "struct=" .. dt.RowStruct:GetFName():ToString())
end

for _, n in ipairs({ "ItemReplacementTable", "QuestTable", "QuestMissionTable", "QuestTaskTable", "EventGiftTable", "MailBoxGiftTable", "ZoneEventActorTable", "EventSpawnTable", "NikkeLostArticleTable", "AchievementTable" }) do
    local ok, err = pcall(dump, n)
    if not ok then out(n, "ERRO", tostring(err)) end
end
if false then for _, n in ipairs({
    "ZoneEnvSpawnTable", "RewardGroupTable", "ItemTable", "ShopItemTable", "ShopTable",
    "ZoneTable", "WorldMapTable", "WorldTable", "IsolatedAreaTable", "ZoneCampTable",
    "ZoneEnvTable", "ItemSpawnTable", "EventItemTable", "CanTable",
}) do
    local ok, err = pcall(dump, n)
    if not ok then out(n, "ERRO", tostring(err)) end
end
end
local dtl = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
local function toStr(v)
    if type(v) == "string" then return v end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and s then return s end
    return tostring(v)
end
for _, name in ipairs({ "ItemReplacementTable", "QuestTable", "QuestMissionTable", "QuestTaskTable", "EventGiftTable", "MailBoxGiftTable", "ZoneEventActorTable", "EventSpawnTable", "NikkeLostArticleTable", "AchievementTable" }) do
    local dt = StaticFindObject("/Game/Local/Data/" .. name .. "." .. name)
    if dt and dt:IsValid() then
        local names = {}
        dtl:GetDataTableRowNames(dt, names)
        local list = {}
        for _, v in ipairs(names) do list[#list + 1] = toStr(v) end
        writeFile("rows_" .. name .. ".txt", table.concat(list, "\n") .. "\n")
    end
end
