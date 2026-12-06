-- Which per-frame BP events exist on the main HUD widget and its child widgets?
local HUD = "/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master_C"
local cls = StaticFindObject(HUD)
if not (cls and cls:IsValid()) then
    out("HUD class not loaded; loading asset")
    for _, pth in ipairs({HUD, "/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master"}) do local ok, r = pcall(function() return LoadAsset(pth) end); out("LoadAsset", pth, ok, tostring(r)) end
    cls = StaticFindObject(HUD)
end
out("HUD class", cls and cls:IsValid() and cls:GetFullName() or "nil")
if not (cls and cls:IsValid()) then return end

local function funcs(c)
    local names = {}
    pcall(function() c:ForEachFunction(function(f) names[#names + 1] = f:GetFName():ToString() end) end)
    return names
end
local c = cls
for depth = 1, 4 do
    if not (c and c:IsValid()) then break end
    local n = funcs(c)
    out(string.format("[%d] %s (%d funcs): %s", depth, c:GetFName():ToString(), #n, table.concat(n, ","):sub(1, 900)))
    c = c:GetSuperStruct()
end

-- Child widgets declared in the HUD's widget tree: which of their classes implement Tick?
local seen = {}
pcall(function()
    local tree = cls.WidgetTree
    out("class WidgetTree", tree and tree:IsValid() and tree:GetFullName() or "nil")
    tree.AllWidgets:ForEach(function(_, w)
        local wc = w:get():GetClass()
        local key = wc:GetFName():ToString()
        if not seen[key] then
            seen[key] = true
            local ok, tick = pcall(function() return StaticFindObject(wc:GetPathName() .. ":Tick") end)
            if ok and tick and tick:IsValid() then out("  child with Tick:", wc:GetFullName(), "e.g.", w:get():GetFName():ToString()) end
        end
    end)
end)
local n = 0; for _ in pairs(seen) do n = n + 1 end
out("child classes seen", n)
