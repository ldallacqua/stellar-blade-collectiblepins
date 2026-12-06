-- Step-by-step probe: why no save scan and no HUD attach.
local p = getPc()
out("pc", p and p:IsValid() and p:GetFullName() or "nil")
for _, field in ipairs({ "CurrentSaveContext", "CurrentLoadContext" }) do
    local ok, ctx = pcall(function() return p[field] end)
    out(field, ok, tostring(ctx), type(ctx))
    if ok and ctx then
        local ok2, sg = pcall(function() return ctx.SaveGameData end)
        out("  .SaveGameData", ok2, tostring(sg), type(sg))
        if ok2 and sg then
            local ok3, v = pcall(function() return sg:IsValid() end)
            out("  IsValid", ok3, tostring(v))
            if ok3 and v then out("  name", sg:GetFullName()) end
        end
    end
end
out("sig", tracker.saveSignature())
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local cls = StaticFindObject("/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master_C")
out("wbl", wbl and wbl:IsValid() and "ok" or "nil", "cls", cls and cls:IsValid() and cls:GetFullName() or "nil")
for _, top in ipairs({ true, false }) do
    local f = {}
    local ok, r = pcall(function() return wbl:GetAllWidgetsOfClass(p, f, cls, top) end)
    local n = 0
    for k, v in pairs(f) do
        n = n + 1
        if n <= 3 then
            local s = tostring(v)
            pcall(function() s = s .. " " .. v:GetFullName() end)
            pcall(function() s = s .. " get=" .. v:get():GetFullName() end)
            out("  item", tostring(k), type(v), s)
        end
    end
    out("GetAll top=" .. tostring(top), ok, tostring(r), "count", n)
end
