-- Resolves item display names in the game's current language, plus the English names
-- the localization keys map to, and writes out/names.tsv (alias \t key \t text).
local lib = StaticFindObject("/Script/SB.Default__SBBlueprintLibrary")
out("lib", lib ~= nil and lib:IsValid())
local dt = StaticFindObject("/Game/Local/Data/ItemTable.ItemTable")
local dtl = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
local names = {}
dtl:GetDataTableRowNames(dt, names)
local keys = dtl:GetDataTableColumnAsString(dt, FName("Name"))
local cats = dtl:GetDataTableColumnAsString(dt, FName("Category"))
local function s(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    if ok then return r end
    return tostring(v)
end
local function at(arr, i)
    local v = arr[i]
    if type(v) == "userdata" then
        local ok, r = pcall(function() return v:get() end)
        if ok and r ~= nil then v = r end
    end
    return s(v)
end
local rows = {}
local want = { NanoSuit = true, Recipe = true, EarRing = true, FaceAccessory = true, Drone = true, Hair = true, Adam = true, Lily = true }
local n = 0
for i = 1, #names do
    local alias = s(names[i])
    local key = at(keys, i)
    local cat = at(cats, i):gsub("ESBItemCategory_", "")
    if want[cat] then
        local ok, txt = pcall(function() return lib:GetLocalizeText(5, key):ToString() end)
        rows[#rows + 1] = alias .. "\t" .. key .. "\t" .. (ok and txt or ("ERRO " .. tostring(txt)))
        n = n + 1
        if n <= 5 then out(rows[#rows]) end
    end
end
writeFile("names.tsv", table.concat(rows, "\n") .. "\n")
out("names", n)
