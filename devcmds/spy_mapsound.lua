-- Espião do hover no mapa: escuta as funções de hover do Blueprint do mapa e anota em
-- out\spy_sound.txt quando disparam, com a posição do ponteiro, o pan e o zoom. Abra o mapa e
-- passe o mouse em ícones do jogo. Rodar de novo desliga. Para sozinho depois de MAX linhas.
--
-- NÃO acrescente ganchos nativos em funções de som da engine (GameplayStatics:PlaySound2D,
-- SpawnSound2D, UserWidget:PlaySound, AudioComponent:Play/SetSound): com eles este espião
-- DERRUBOU O JOGO (2026-12-06) no primeiro hover, logo depois de IconHover disparar. Os ganchos
-- de Blueprint abaixo funcionaram.
local MAX = 300
local MAP = "/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C:"

if _G.COLLECTIBLEPINS_SPY_SOUND then
    for _, h in ipairs(_G.COLLECTIBLEPINS_SPY_SOUND) do pcall(UnregisterHook, h[1], h[2], h[3]) end
    _G.COLLECTIBLEPINS_SPY_SOUND = nil
    out("espião de som desligado")
    return
end

local function v(p)
    local ok, x = pcall(function() return p:get() end)
    if not ok then x = p end
    if type(x) ~= "userdata" then return tostring(x) end
    local okF, f = pcall(function() return x:GetFullName() end)
    if okF and f then return f end
    local ok2, s = pcall(function() return x:ToString() end)
    if ok2 and s then return s end
    local okX, sx = pcall(function() return string.format("(%.1f,%.1f)", x.X, x.Y) end)
    if okX then return sx end
    return "<" .. tostring(x) .. ">"
end

local FNS = {
    MAP .. "IconHover",
    MAP .. "IconUnHover",
    MAP .. "IconHoveredEvent",
    MAP .. "IconUnhoveredEvent",
    MAP .. "PlayMoveSound",
}

local n = 0
writeFile("spy_sound.txt", string.format("espião de som ligado (%.1f)\n", os.clock()))
local hooks = {}
for _, fn in ipairs(FNS) do
    local short = fn:match("[:.]([%w_]+)$")
    local ok, pre, post = pcall(RegisterHook, fn, function(ctx, ...)
        if n >= MAX then return end
        n = n + 1
        local args, parts = { ... }, {}
        for i = 1, math.min(#args, 4) do parts[i] = v(args[i]) end
        local extra = ""
        if short == "IconHover" and n < 50 then
            pcall(function()
                local m = ctx:get()
                local pt = m.WB_Map_Pointer
                extra = " ponteiro=" .. pt:GetClass():GetFullName()
                local pp = m.PointerPosition
                extra = extra .. string.format(" PointerPosition=(%.1f,%.1f)", pp.X, pp.Y)
                local r = pt.RenderTransform
                extra = extra .. string.format(" ponteiro rt=(%.1f,%.1f)", r.Translation.X, r.Translation.Y)
                extra = extra .. string.format(" pan=(%.1f,%.1f) zoom=%.2f", m.CurrentPosX, m.CurrentPosY, m.CurrentSize)
            end)
        end
        pcall(writeFile, "spy_sound.txt", string.format("%.2f %s ctx=%s (%s)%s\n", os.clock(), short, v(ctx), table.concat(parts, ", "), extra), "a")
    end)
    if ok then hooks[#hooks + 1] = { fn, pre, post } end
    out(short, ok and "ok" or tostring(pre))
end
_G.COLLECTIBLEPINS_SPY_SOUND = hooks
out("espião de som ligado: " .. #hooks .. " funções; resultado em out\\spy_sound.txt")
