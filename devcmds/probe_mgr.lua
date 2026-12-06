local p = getPc()
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local t0 = os.clock()
local gi = GS:GetGameInstance(p)
out("gi", gi and gi:IsValid() and gi:GetFullName() or "nil", string.format("%.3f ms", (os.clock()-t0)*1000))
local mgr = gi.SaveObjectManager
out("mgr", mgr and mgr:IsValid() and mgr:GetFullName() or "nil")
local t1 = os.clock()
mgr.SaveObjectList:ForEach(function(i, e)
    local info = e:get()
    local sg = info.SaveGameObject
    local nm = (sg and sg:IsValid()) and sg:GetFullName() or "invalid"
    local inv = 0
    pcall(function() sg.DataMap_SBItem:ForEach(function(_, v) inv = inv + v:get().Inventory:GetArrayNum() end) end)
    out(i, "slot=" .. info.SaveSlotName:ToString(), "type=" .. tostring(info.SaveObjectType), nm, "inv=" .. inv)
end)
out("list", string.format("%.3f ms", (os.clock()-t1)*1000))
