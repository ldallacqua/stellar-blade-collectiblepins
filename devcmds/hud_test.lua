-- Hooks AHUD::ReceiveDrawHUD and draws a test line, to check whether the mod can draw on screen.
local hud = FindFirstOf("HUD")
out("hud", hud and hud:IsValid() and hud:GetFullName() or "nil")
if hud and hud:IsValid() then out("bShowHUD", tostring(hud.bShowHUD)) end
if _G.COLLECTIBLEPINS_HUD_HOOK then
    pcall(function() UnregisterHook("/Script/Engine.HUD:ReceiveDrawHUD", _G.COLLECTIBLEPINS_HUD_HOOK[1], _G.COLLECTIBLEPINS_HUD_HOOK[2]) end)
end
_G.COLLECTIBLEPINS_HUD_CALLS = 0
local ok, pre, post = pcall(function()
    return RegisterHook("/Script/Engine.HUD:ReceiveDrawHUD", function(ctx, sizeX, sizeY)
        _G.COLLECTIBLEPINS_HUD_CALLS = _G.COLLECTIBLEPINS_HUD_CALLS + 1
        local h = ctx:get()
        h:DrawRect({ R = 0, G = 0, B = 0, A = 0.55 }, 40, 40, 520, 44)
        h:DrawText("CollectiblePins: teste de desenho na tela", { R = 1.0, G = 0.55, B = 0.8, A = 1.0 }, 56, 50, nil, 1.5, false)
    end)
end)
_G.COLLECTIBLEPINS_HUD_HOOK = { pre, post }
out("hook", ok, tostring(pre), tostring(post))
