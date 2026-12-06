-- Lists the string tables already in memory and which of them has a given key (default: a
-- character name key from CharacterTable). Never loads anything: FindAllOf only sees loaded objects.
-- Usage: copy to out/cmd.lua; optional global `probeKey` before it.
local key = probeKey or "Char_M_Raven_Name"
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
local all = FindAllOf("StringTable") or {}
out("string tables loaded:", #all)
for _, st in ipairs(all) do
    local full = st:GetFullName()                     -- "StringTable /Game/Local/Localize/X.X"
    local path = full:match("^%S+%s+(.+)$") or full
    local text = ""
    pcall(function() text = ktl:TextFromStringTable(FName(path), key):ToString() end)
    out(path, (text ~= "" and text ~= key) and ("-> " .. text) or "")
end
