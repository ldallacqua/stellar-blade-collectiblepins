-- Times StaticFindObject for each icon texture icons.lua looks up (the first compass build spent
-- ~386 ms in icons.ready + icons.texture, 2026-12-06). Reads only. Usage: copy to out/cmd.lua.
local BASE = "/Game/Art/UI/Texture/"
local seen = {}
for _, list in pairs(shared.icons.BY_CAT) do
    for _, rel in ipairs(list) do
        if not seen[rel] then
            seen[rel] = true
            local short = rel:match("([%w_]+)$")
            local path = BASE .. rel .. "." .. short
            local t0 = os.clock()
            local t = StaticFindObject(path)
            local ok = t and t:IsValid()
            out(string.format("%-40s %7.1f ms %s", rel, (os.clock() - t0) * 1000, ok and "found" or "MISSING"))
        end
    end
end
local t0 = os.clock()
for _ = 1, 100 do StaticFindObject("/Script/UMG.TextBlock") end
out(string.format("StaticFindObject(/Script/UMG.TextBlock) %.1f us", (os.clock() - t0) * 1e4))
