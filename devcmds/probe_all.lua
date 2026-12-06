local t0 = os.clock()
local all = FindAllOf("SBSaveGame") or {}
out("FindAllOf", #all, string.format("%.0f ms", (os.clock()-t0)*1000))
for _, sg in ipairs(all) do
    local inv, env = 0, 0
    pcall(function() sg.DataMap_SBItem:ForEach(function(_, v) inv = inv + v:get().Inventory:GetArrayNum() end) end)
    out(sg:GetFullName(), string.format("addr=%x", sg:GetAddress()), "inv=" .. inv)
end
local p = getPc()
for _, f in ipairs({"CurrentSaveContext","CurrentLoadContext"}) do
    local sg = p[f].SaveGameData
    out(f, string.format("addr=%x", sg:GetAddress()))
    local o = p[f].OverrideSaveGameData
    out(f .. ".Override", o and string.format("addr=%x valid=%s", o:GetAddress(), tostring(o:IsValid())) or "nil")
end
