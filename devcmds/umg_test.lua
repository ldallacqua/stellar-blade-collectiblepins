-- Adds a text to the game's own HUD canvas, to check that UMG widgets made from Lua show on screen.
local function note(s) local f = io.open(outDir .. "probe.txt", "a"); f:write(s .. "\n"); f:close() end
local function step(name, fn)
    note("START " .. name)
    local ok, r = pcall(fn)
    note((ok and "OK " or "ERR ") .. name .. ": " .. tostring(r))
    out(name, ok, tostring(r))
    return ok, r
end
os.remove(outDir .. "probe.txt")

local pc = FindFirstOf("PlayerController")
step("zone", function()
    local zv = pc.Pawn.CurrentZoneVolume
    return zv and zv:IsValid() and zv.ZoneAlias:ToString() or "nil"
end)
local hudw
step("hud widget", function()
    for _, w in ipairs(FindAllOf("WB_MainHUD_Master_C") or {}) do
        if w:IsValid() and w:IsInViewport() then hudw = w end
    end
    return hudw and hudw:GetFullName() or "nil"
end)
if not hudw then return end
local canvas = hudw.WidgetTree.RootWidget
step("remove old", function()
    if _G.OP_TEST and _G.OP_TEST:IsValid() then _G.OP_TEST:RemoveFromParent(); return "removed" end
    return "none"
end)
local tb
step("construct", function()
    tb = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), hudw.WidgetTree, FName("CollectiblePinsText_" .. math.floor(os.clock() * 1000)))
    return tb and tb:IsValid() and tb:GetFullName() or "nil"
end)
if not (tb and tb:IsValid()) then return end
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
step("text", function() tb:SetText(ktl:Conv_StringToText("CollectiblePins: teste na tela - Paixão Vermelha  123 m")); return "ok" end)
step("color", function() tb:SetColorAndOpacity({ SpecifiedColor = { R = 1, G = 0.55, B = 0.82, A = 1 }, ColorUseRule = 0 }); return "ok" end)
step("shadow", function() tb:SetShadowOffset({ X = 2, Y = 2 }); tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.9 }); return "ok" end)
step("font", function() local f = tb.Font; f.Size = 22; tb:SetFont(f); return tb.Font.Size end)
step("visibility", function() tb:SetVisibility(3); return "ok" end)
local slot
step("add to canvas", function() slot = canvas:AddChildToCanvas(tb); return slot and slot:GetFullName() or "nil" end)
if slot then
    step("slot layout", function()
        slot:SetAutoSize(true)
        slot:SetAnchors({ Minimum = { X = 0.5, Y = 0 }, Maximum = { X = 0.5, Y = 0 } })
        slot:SetAlignment({ X = 0.5, Y = 0 })
        slot:SetPosition({ X = 0, Y = 140 })
        slot:SetZOrder(1000)
        return "ok"
    end)
end
_G.OP_TEST = tb
note("DONE")
