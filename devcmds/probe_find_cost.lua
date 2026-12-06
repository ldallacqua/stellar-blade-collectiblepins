-- Is the first StaticFindObject of a loaded asset slow and the second fast? And LoadAsset on an
-- asset that is already loaded? Uses UI textures that are loaded in every world (out/textures_ui.txt)
-- and that the mod never looks up. Has one LoadAsset, of a texture that is already loaded: run only
-- in a stable world, never while loading. Usage: copy to out/cmd.lua.
-- Result (2026-12-06): first lookups 20-195 ms, second ~0; LoadAsset of a loaded asset ~21 ms, and
-- it does not make the next StaticFindObject cheap.
local B = "/Game/Art/UI/Texture/Album/Icons/"
local function t(name, f)
    local t0 = os.clock()
    local o = f()
    out(string.format("%-46s %7.1f ms %s", name, (os.clock() - t0) * 1000, (o and o:IsValid()) and "found" or "missing"))
end
for _, n in ipairs({ "Icon_AlbumNoti", "Icon_Fish", "Icon_Native" }) do
    local p = B .. n .. "." .. n
    t("StaticFindObject " .. n .. " (1st)", function() return StaticFindObject(p) end)
    t("StaticFindObject " .. n .. " (2nd)", function() return StaticFindObject(p) end)
end
local p = B .. "Icon_Passcode_Used.Icon_Passcode_Used"
t("LoadAsset Icon_Passcode_Used (1st)", function() return LoadAsset(p) end)
t("StaticFindObject Icon_Passcode_Used (after)", function() return StaticFindObject(p) end)
