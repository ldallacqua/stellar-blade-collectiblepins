-- Read-only: the map widget class path, whether it implements Tick/Construct, and the cost of
-- finding map volumes with GetAllActorsOfClass.
local p = getPc()
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local found = {}
local t0 = os.clock()
local cls
for _, path in ipairs({ "/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C", "/Game/Art/UI/Widget/GameMenu/WB_GameMenu_Map.WB_GameMenu_Map_C" }) do
    local c = StaticFindObject(path); if c and c:IsValid() then cls = c end
end
if not cls then
    -- fall back: get the class from a live instance via the menu
    local top = {}
    wbl:GetAllWidgetsOfClass(p, top, StaticFindObject("/Script/UMG.UserWidget"), false)
    for _, v in ipairs(top) do local w = unwrap(v); if w:IsValid() and w:GetClass():GetFName():ToString() == "WB_GameMenu_Map_C" then cls = w:GetClass() end end
end
out("class", cls and cls:GetFullName() or "nil", string.format("%.1f ms", (os.clock() - t0) * 1000))
if cls then
    local path = cls:GetFullName():match("^%S+%s+(.+)$")
    for _, f in ipairs({ "Tick", "Construct", "PreConstruct", "OnPaint" }) do
        local fn = StaticFindObject(path .. ":" .. f)
        out(f, fn and fn:IsValid() and "yes" or "no")
    end
end
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local vc = StaticFindObject("/Script/SB.SBWorldMapVolume")
local t1 = os.clock()
local acts = {}
GS:GetAllActorsOfClass(p, vc, acts)
out("GetAllActorsOfClass", #acts, string.format("%.2f ms", (os.clock() - t1) * 1000))
for _, v in ipairs(acts) do local a = unwrap(v); out("  vol", a.MapAlias:ToString()) end
