-- Which of the game's own icon textures are loaded right now? One FindAllOf("Texture2D")
-- (~0.5 s freeze, run it in a stable world, never while loading), then only names are read.
-- No LoadAsset, no StaticFindObject probing (a missing path costs ~380 ms each).
-- Writes every loaded UI texture to out\textures_ui.txt and prints the candidates per category.
local want = {
    can = { "Icon_Item_Can" },
    memory = { "Icon_MemoryStick_A", "Icon_MemoryStick_B", "Icon_MemoryChip_C" },
    document = { "Icon_Document_04", "Icon_Book", "Icon_Document_00" },
    passcode = { "Icon_Passcode_Owend" },
    outfit = { "costume_material_00" },
    exospine = { "Exospine_Icon_03" },
    gear = { "GearIcon_02" },
    cores = { "BodyCore", "betacore", "WeaponCore", "DroneCore", "TumblerCore" },
    box = { "Icon_AmmoBox", "material" },
    map = { "Icon_Map_Extra", "Icon_Map_Sub", "Icon_Map_Main", "Map_Pointer", "Map_Toast_IconBG", "Deco_marker", "HUD_Icon_Sub", "scan_marker" },
}
local t0 = os.clock()
local all = FindAllOf("Texture2D") or {}
local findMs = (os.clock() - t0) * 1000
local ui, byShort = {}, {}
for _, tex in ipairs(all) do
    local ok, n = pcall(function() return tex:GetFullName() end)
    if ok and n and n:find("/Art/UI/", 1, true) then
        ui[#ui + 1] = n
        local short = n:match("%.([%w_]+)$")
        if short then byShort[short] = n end
    end
end
table.sort(ui)
writeFile("textures_ui.txt", table.concat(ui, "\n") .. "\n")
out(string.format("Texture2D carregadas: %d (busca %.0f ms), da UI: %d -> out\\textures_ui.txt", #all, findMs, #ui))
for cat, list in pairs(want) do
    local parts = {}
    for _, s in ipairs(list) do parts[#parts + 1] = s .. "=" .. (byShort[s] and "SIM" or "não") end
    out(cat, table.concat(parts, "  "))
end
