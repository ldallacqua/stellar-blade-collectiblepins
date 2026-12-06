-- Times the calls the mod makes repeatedly, to confirm none of them stalls the frame.
local function t(label, f, n)
    n = n or 1
    local t0 = os.clock()
    local ok, r
    for _ = 1, n do ok, r = pcall(f) end
    out(label, string.format("%.3f ms", (os.clock() - t0) * 1000 / n), ok and tostring(r) or ("ERRO " .. tostring(r)))
end
local p = getPc()
t("getPc", function() return getPc() ~= nil end, 100)
t("contextSaves", function() return #tracker.contextSaves() end, 100)
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local cls = StaticFindObject("/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master_C")
t("GetAllWidgetsOfClass", function() local f = {}; wbl:GetAllWidgetsOfClass(p, f, cls, true); return #f end, 10)
local root = _G.COLLECTIBLEPINS_UI_ROOT
out("ui root", root and root:IsValid() and root:GetFullName() or "nil")
