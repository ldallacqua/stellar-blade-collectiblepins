-- Switches the game's language in memory (SetCurrentCulture(.., false): not saved to the game's
-- settings) and the mod's texts with it. Used for English screenshots on a PT-BR install; the
-- game goes back to its own language at the next start, or run this again with WANT = "pt-BR".
-- Menus opened afterwards use the new language; HUD texts that already exist may keep the old
-- one until they are rebuilt. Usage: edit WANT, copy to out/cmd.lua (dev channel).
local WANT = "en"
local kil = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
local function s(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    return ok and r or tostring(v)
end
local before = s(kil:GetCurrentCulture())
kil:SetCurrentCulture(WANT, false)
local after = s(kil:GetCurrentCulture())
shared.setLang(WANT:lower():find("^pt") and "pt" or "en")
out("culture", before, "->", after, "| mod texts:", shared.text("legend"))
