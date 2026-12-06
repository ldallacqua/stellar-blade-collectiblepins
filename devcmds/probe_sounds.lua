-- Lists loaded sound assets whose path looks like UI sound (FindAllOf: ~0.5 s freeze per class).
-- Writes out\sounds_ui.txt. Stable world only, not while loading.
local lines, total = {}, 0
for _, cls in ipairs({ "SoundCue", "SoundWave" }) do
    local all = FindAllOf(cls) or {}
    for _, o in ipairs(all) do
        total = total + 1
        local ok, n = pcall(function() return o:GetFullName() end)
        if ok and n and (n:find("/UI") or n:find("UI_") or n:lower():find("hover") or n:lower():find("focus") or n:lower():find("cursor")) then
            lines[#lines + 1] = n
        end
    end
end
table.sort(lines)
writeFile("sounds_ui.txt", table.concat(lines, "\n") .. "\n")
out(string.format("%d sons carregados, %d de interface -> out\\sounds_ui.txt", total, #lines))
