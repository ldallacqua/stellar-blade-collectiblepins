-- Finds which way of reading item names is safe. Each step is logged to out/probe.txt
-- before it runs, so after a crash the last START line names the culprit.
local function note(s)
    local f = io.open(outDir .. "probe.txt", "a"); f:write(s .. "\n"); f:close()
end
local function step(name, fn)
    note("START " .. name)
    local ok, r = pcall(fn)
    note((ok and "OK " or "ERR ") .. name .. ": " .. tostring(r))
    out(name, ok, tostring(r))
    return ok and r or nil
end
local function s(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    if ok then return r end
    return tostring(v)
end

os.remove(outDir .. "probe.txt")
local KEY = "Item_BS_38_Name"
local st = step("find ItemStringTable", function()
    local o = StaticFindObject("/Game/Local/Localize/ItemStringTable.ItemStringTable")
    return o and o:IsValid() and o:GetFullName() or "not loaded"
end)
local ksl = StaticFindObject("/Script/Engine.Default__KismetStringLibrary")
local kst = StaticFindObject("/Script/Engine.Default__KismetStringTableLibrary")
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
step("libs", function() return tostring(ksl and ksl:IsValid()) .. " " .. tostring(kst and kst:IsValid()) .. " " .. tostring(ktl and ktl:IsValid()) end)
step("FString param (Len)", function() return ksl:Len("abcde") end)
local tableId = nil
step("registered tables", function()
    local list = kst:GetRegisteredStringTables()
    local names = {}
    local function add(v) local n = s(v); names[#names + 1] = n; if n:find("ItemStringTable") then tableId = n end end
    if type(list) == "table" then for _, v in ipairs(list) do add(v) end
    else list:ForEach(function(_, e) add(e:get()) end) end
    return #names .. " tabelas; item=" .. tostring(tableId)
end)
tableId = tableId or "/Game/Local/Localize/ItemStringTable.ItemStringTable"
step("FString return (source string)", function() return s(kst:GetTableEntrySourceString(FName(tableId), KEY)) end)
step("keys count", function()
    local keys = kst:GetKeysFromStringTable(FName(tableId))
    local n = 0
    if type(keys) == "table" then n = #keys else keys:ForEach(function() n = n + 1 end) end
    return n
end)
step("FText return (Conv_StringToText)", function() return s(ktl:Conv_StringToText("abc")) end)
step("FText return (TextFromStringTable)", function() return s(ktl:TextFromStringTable(FName(tableId), KEY)) end)
note("DONE")
