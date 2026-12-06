-- Find widgets with "map" in class or name inside the game menu, with their visibility and path.
local p = getPc()
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local cls = StaticFindObject("/Game/Art/UI/Widget/GameMenu/WB_GameMenu_Master.WB_GameMenu_Master_C")
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local function cname(o) return o:GetClass():GetFName():ToString() end
local menu
local top = {}
wbl:GetAllWidgetsOfClass(p, top, StaticFindObject("/Script/UMG.UserWidget"), true)
for _, v in ipairs(top) do local w = unwrap(v); if w:IsValid() and cname(w) == "WB_GameMenu_Master_C" then menu = w end end
out("menu", menu and menu:GetFullName() or "nil")
local visited = 0
local function walk(w, depth, path)
    if visited > 20000 or depth > 25 or not (w and w:IsValid()) then return end
    visited = visited + 1
    local c, n = cname(w), w:GetFName():ToString()
    local here = path .. "/" .. n
    if (c .. n):lower():find("map") then
        local vis = "?"; pcall(function() vis = tostring(w:GetVisibility()) end)
        out(depth, c, n, "vis=" .. vis, here:sub(-160))
    end
    pcall(function()
        local tree = w.WidgetTree
        if tree and tree:IsValid() and tree.RootWidget and tree.RootWidget:IsValid() then walk(tree.RootWidget, depth + 1, here) end
    end)
    pcall(function() for _, k in ipairs(w:GetAllChildren()) do walk(unwrap(k), depth + 1, here) end end)
    pcall(function() local k = w:GetContent(); if k and k:IsValid() then walk(k, depth + 1, here) end end)
end
walk(menu, 0, "")
out("visited", visited)
