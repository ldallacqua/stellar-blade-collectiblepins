-- Read-only: every Font and FontFace asset loaded now (one FindAllOf each, ~0.5 s freeze), to pick
-- a game font for the mod's text (docs/UI-REVIEW.md P1-1). Stable world only, not while loading.
local res = {}
for _, cls in ipairs({ "Font", "FontFace" }) do
    local all = FindAllOf(cls) or {}
    for _, f in ipairs(all) do
        if f:IsValid() then res[#res + 1] = cls .. "\t" .. f:GetFullName():gsub("^%S+%s+", "") end
    end
end
table.sort(res)
out(table.concat(res, "\n"))
