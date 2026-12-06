-- First StaticFindObject of the can-collection textures (/Game/Art/UI/Texture/Can/*). The mod's can
-- icon, Item/Icon_Can_s, is loaded only once the world streams in, and its first lookup cost 240 ms
-- at entry (run C7, 2026-12-06), while textures that already exist in the loading screen cost
-- ~18 ms. A can texture that is cheap here may exist early too. Reads only. Usage: copy to out/cmd.lua.
local B = "/Game/Art/UI/Texture/Can/"
for _, n in ipairs({ "can_title", "can_num", "can_dash", "can_lock", "title", "Direction", "FrameRewards" }) do
    local p = B .. n .. "." .. n
    local t0 = os.clock()
    local o = StaticFindObject(p)
    out(string.format("%-14s %7.1f ms %s", n, (os.clock() - t0) * 1000, (o and o:IsValid()) and "found" or "missing"))
end
