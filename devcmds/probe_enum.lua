-- Numeric values of the ESBObjectState enum (save field EnvActivate: Enable/Disable), because
-- UE4SS returns an enum ByteProperty as a number. Read-only; one StaticFindObject (~0.4 s if the
-- path is missing).
local e = StaticFindObject("/Script/SB.ESBObjectState")
out("enum", e and e:IsValid() and e:GetFullName() or "nil")
if not (e and e:IsValid()) then return end
local ok, err = pcall(function()
    e:ForEachName(function(n, v) out("name", n:ToString(), v) end)
end)
if not ok then out("ForEachName erro", tostring(err)) end
for v = 0, 3 do
    local ok2, r = pcall(function() return e:GetNameByValue(v):ToString() end)
    out("value", v, ok2 and r or ("erro " .. tostring(r)))
end
