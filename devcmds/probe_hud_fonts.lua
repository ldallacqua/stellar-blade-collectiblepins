-- Read-only: which fonts the game's own HUD text uses, to reuse one in the mod's compass
-- (docs/UI-REVIEW.md P1-1). Walks the HUD widget tree from the mod's compass root (its parent is
-- the HUD's root canvas) and lists every TextBlock with its font object, typeface, size and text.
-- Runs as shared.pendingJob, inside the compass Tick hook (widgets are read only there).
-- Output: out\hud_fonts.txt. Needs the compass on screen (in a world, HUD visible).
shared.pendingJob = function()
    local lines = {}
    local function add(...) lines[#lines + 1] = table.concat({ ... }, "\t") end
    local root = _G.COLLECTIBLEPINS_UI_ROOT
    if not (root and root:IsValid()) then add("no compass root"); writeFile("hud_fonts.txt", table.concat(lines, "\n") .. "\n"); return end
    local top = root:GetParent()
    local seen, n = 0, 0
    local function walk(w, depth)
        if seen > 600 or depth > 12 or not (w and w:IsValid()) then return end
        seen = seen + 1
        local cls = w:GetClass():GetFName():ToString()
        if cls == "TextBlock" then
            n = n + 1
            local f = w.Font
            local fo = f.FontObject
            local fname = (fo and fo:IsValid()) and fo:GetFullName() or "nil"
            local txt = ""
            pcall(function() txt = w:GetText():ToString() end)
            add(string.format("%d", depth), w:GetFName():ToString(), fname, f.TypefaceFontName:ToString(), tostring(f.Size), (txt:gsub("[\r\n]", " ")):sub(1, 40))
        end
        local okc, count = pcall(function() return w:GetChildrenCount() end)
        if okc and count and count > 0 then
            for i = 0, count - 1 do walk(w:GetChildAt(i), depth + 1) end
        end
        -- A UserWidget keeps its own tree under WidgetTree.RootWidget.
        local okt, sub = pcall(function() return w.WidgetTree and w.WidgetTree.RootWidget end)
        if okt and sub and sub:IsValid() and depth < 12 then walk(sub, depth + 1) end
    end
    walk(top, 0)
    add(string.format("-- %d widgets, %d text blocks", seen, n))
    writeFile("hud_fonts.txt", table.concat(lines, "\n") .. "\n")
end
out("agendado: hud_fonts.txt no próximo tick da bússola")
