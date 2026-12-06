-- Espião: escuta RPCs do PlayerController ligados a objetos, conquistas e itens e anota os
-- argumentos em out\spy.txt, para descobrir qual evento o jogo usa quando você pega algo.
-- Rodar de novo desliga (UnregisterHook). Para sozinho depois de MAX linhas (no carregamento o
-- jogo repete conquistas e itens às centenas).
local PC = "/Script/SB.SBNetworkPlayerController:"
local MAX = 400

if _G.COLLECTIBLEPINS_SPY then
    for _, h in ipairs(_G.COLLECTIBLEPINS_SPY) do pcall(UnregisterHook, h[1], h[2], h[3]) end
    _G.COLLECTIBLEPINS_SPY = nil
    out("espião desligado")
    return
end

local function v(p)
    local ok, x = pcall(function() return p:get() end)
    if not ok then return "?" end
    if type(x) ~= "userdata" then return tostring(x) end
    local ok2, s = pcall(function() return x:ToString() end)
    if ok2 and s then return s end
    local items = {}
    local ok3 = pcall(function()
        x:ForEach(function(_, e)
            local val = e:get()
            local o, s2 = pcall(function() return val:ToString() end)
            items[#items + 1] = o and s2 or tostring(val)
        end)
    end)
    if ok3 then return "[" .. table.concat(items, ",") .. "]" end
    return "<" .. tostring(x) .. ">"
end

local FNS = {
    "ServerRequest_ZoneEnvChangeState",
    "ClientBroadcast_ZoneEnvChangeState",
    "ClientBroadcast_ZoneEnvChangeEnable",
    "ServerRequest_ActorProgressAchievement",
    "ServerRequest_ActorProgressAchievementId",
    "ServerRequest_ActorCompleteAchievement",
    "ClientBroadcast_ActorProgressAchievement",
    "ServerRequest_ItemBucketItemAdd",
    "ClientBroadcast_ItemBucketItemAdd",
    "ServerRequest_ItemBucketRewardGroupDrop",
}

local n = 0
writeFile("spy.txt", string.format("espião ligado (%.1f)\n", os.clock()))
local hooks = {}
for _, fn in ipairs(FNS) do
    local ok, pre, post = pcall(RegisterHook, PC .. fn, function(ctx, ...)
        if n >= MAX then return end
        n = n + 1
        local args, parts = { ... }, {}
        for i = 1, math.min(#args, 8) do parts[i] = v(args[i]) end
        pcall(writeFile, "spy.txt", string.format("%.1f %s(%s)\n", os.clock(), fn, table.concat(parts, ", ")), "a")
    end)
    if ok then hooks[#hooks + 1] = { PC .. fn, pre, post } end
    out(fn, ok and "ok" or tostring(pre))
end
_G.COLLECTIBLEPINS_SPY = hooks
out("espião ligado: " .. #hooks .. " funções; resultado em out\\spy.txt")
