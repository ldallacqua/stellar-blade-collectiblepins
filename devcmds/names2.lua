-- Item display names from ItemStringTable, in the game's current language and in English.
-- The English pass switches the culture in memory only (not saved) and restores it.
-- Writes out/names.tsv: alias \t key \t category \t current-language name \t English name
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
local kil = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
local dtl = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
local dt = StaticFindObject("/Game/Local/Data/ItemTable.ItemTable")
local TID = FName("/Game/Local/Localize/ItemStringTable.ItemStringTable")
local function s(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" then
        local ok, r = pcall(function() return v:ToString() end)
        if ok and r then return r end
        ok, r = pcall(function() return v:get():ToString() end)
        if ok and r then return r end
    end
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
dtl:GetDataTableRowNames(dt, rows)
local keys = dtl:GetDataTableColumnAsString(dt, FName("Name"))
local cats = dtl:GetDataTableColumnAsString(dt, FName("Category"))
local want = { NanoSuit = true, Recipe = true, EarRing = true, FaceAccessory = true, Drone = true, Hair = true, Adam = true, Lily = true }
local items = {}
for i = 1, #rows do
    local cat = at(cats, i):gsub("ESBItemCategory_", "")
    if want[cat] then items[#items + 1] = { alias = s(rows[i]), key = at(keys, i), cat = cat } end
end
local function pass(field)
    for _, it in ipairs(items) do
        local ok, r = pcall(function() return ktl:TextFromStringTable(TID, it.key):ToString() end)
        it[field] = ok and r or ""
    end
end
local cur = s(kil:GetCurrentCulture())
out("culture", cur, "items", #items)
pass("local")
if cur ~= "en" then
    kil:SetCurrentCulture("en", false)
    pass("en")
    kil:SetCurrentCulture(cur, false)
else
    for _, it in ipairs(items) do it.en = it["local"] end
end
out("culture after", s(kil:GetCurrentCulture()))
local lines = {}
for _, it in ipairs(items) do
    lines[#lines + 1] = table.concat({ it.alias, it.key, it.cat, it["local"], it.en }, "\t")
end
writeFile("names.tsv", table.concat(lines, "\n") .. "\n")
for i = 1, math.min(6, #lines) do out(lines[i]) end
