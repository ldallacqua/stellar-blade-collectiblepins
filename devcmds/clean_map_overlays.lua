local p = getPc()
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local top = {}
wbl:GetAllWidgetsOfClass(p, top, StaticFindObject("/Script/UMG.UserWidget"), true)
local menu
for _, v in ipairs(top) do local w = unwrap(v); if w:IsValid() and w:GetClass():GetFName():ToString() == "WB_GameMenu_Master_C" then menu = w end end
if not menu then out("menu not open") return end
local function children(w)
    local kids = {}
    pcall(function() local t = w.WidgetTree; if t and t:IsValid() and t.RootWidget and t.RootWidget:IsValid() then kids[#kids + 1] = t.RootWidget end end)
    pcall(function() local n = w:GetChildrenCount(); if n < 200 then for i = 0, n - 1 do kids[#kids + 1] = w:GetChildAt(i) end end end)
    pcall(function() local k = w:GetContent(); if k and k:IsValid() then kids[#kids + 1] = k end end)
    return kids
end
local function find(w, name, depth)
    if depth > 10 or not (w and w:IsValid()) then return nil end
    if w:GetFName():ToString() == name then return w end
    for _, k in ipairs(children(w)) do local r = find(k, name, depth + 1); if r then return r end end
    return nil
end
local map = find(menu, "WB_Map_Set", 0)
if not map then out("no map") return end
local host = map.Overlay_Active:GetParent()
local t0 = os.clock()
local cnt = host:GetChildrenCount()
local removed = 0
for i = cnt - 1, 0, -1 do
    if removed >= 9000 then break end
    local w = host:GetChildAt(i)
    if w and w:IsValid() and w:GetFName():ToString():find("^CollectiblePins") then host:RemoveChildAt(i); removed = removed + 1 else break end
end
out("count", cnt, "removed", removed, "left", host:GetChildrenCount(), string.format("ms %.0f", (os.clock() - t0) * 1000))
