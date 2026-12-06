-- Read-only: where the game's own HUD compass sits (Text_N/E/S/W and the objective distances), and
-- whether it is visible now, so the mod's compass can avoid it. For each ancestor of Text_N up to
-- the HUD root: name, class, visibility and canvas slot layout. Runs as shared.pendingJob inside the
-- compass Tick hook. Output: out\hud_compass.txt.
shared.pendingJob = function()
    local lines = {}
    local function add(...) lines[#lines + 1] = table.concat({ ... }, "\t") end
    local root = _G.COLLECTIBLEPINS_UI_ROOT
    if not (root and root:IsValid()) then writeFile("hud_compass.txt", "no compass root\n"); return end
    local target
    local seen = 0
    local function walk(w, depth)
        if target or seen > 3000 or depth > 14 or not (w and w:IsValid()) then return end
        seen = seen + 1
        if w:GetFName():ToString() == "Text_N" then target = w; return end
        local okc, count = pcall(function() return w:GetChildrenCount() end)
        if okc and count and count > 0 then for i = 0, count - 1 do walk(w:GetChildAt(i), depth + 1) end end
        local okt, sub = pcall(function() return w.WidgetTree and w.WidgetTree.RootWidget end)
        if okt and sub and sub:IsValid() then walk(sub, depth + 1) end
    end
    walk(root:GetParent(), 0)
    if not target then writeFile("hud_compass.txt", "Text_N not found in " .. seen .. " widgets\n"); return end
    local vs = { [0] = "Visible", "Collapsed", "Hidden", "HitTestInvisible", "SelfHitTestInvisible" }
    local w, depth = target, 0
    while w and w:IsValid() and depth < 20 do
        local cls = w:GetClass():GetFName():ToString()
        local vis = "?"
        pcall(function() vis = vs[w:GetVisibility()] or tostring(w:GetVisibility()) end)
        local shown = "?"
        pcall(function() shown = tostring(w:IsVisible()) end)
        local layout = ""
        pcall(function()
            local s = w.Slot
            if s and s:IsValid() and s:GetClass():GetFName():ToString() == "CanvasPanelSlot" then
                local p, z, a, al = s:GetPosition(), s:GetSize(), s:GetAnchors(), s:GetAlignment()
                layout = string.format("pos(%.0f,%.0f) size(%.0f,%.0f) anchors(%.2f,%.2f..%.2f,%.2f) align(%.2f,%.2f)",
                    p.X, p.Y, z.X, z.Y, a.Minimum.X, a.Minimum.Y, a.Maximum.X, a.Maximum.Y, al.X, al.Y)
            elseif s and s:IsValid() and s:GetClass():GetFName():ToString() == "OverlaySlot" then
                local pd = s.Padding
                layout = string.format("OverlaySlot h=%s v=%s padding(%.0f,%.0f,%.0f,%.0f)", tostring(s.HorizontalAlignment),
                    tostring(s.VerticalAlignment), pd.Left, pd.Top, pd.Right, pd.Bottom)
            elseif s and s:IsValid() then
                layout = s:GetClass():GetFName():ToString()
            end
            local d = w:GetDesiredSize()
            layout = layout .. string.format(" desired(%.0f,%.0f)", d.X, d.Y)
        end)
        local opacity = ""
        pcall(function() opacity = string.format("opacity %.2f", w:GetRenderOpacity()) end)
        add(depth, w:GetFName():ToString(), cls, vis, "IsVisible=" .. shown, opacity, layout)
        local parent
        pcall(function() parent = w:GetParent() end)
        if not (parent and parent:IsValid()) then
            -- Leaving a UserWidget's tree: continue from the UserWidget that owns this tree.
            pcall(function() parent = w:GetOuter() and w:GetOuter():GetOuter() end)
            if parent and parent:IsValid() and parent:GetClass():GetFName():ToString() == "WidgetTree" then parent = parent:GetOuter() end
        end
        w, depth = parent, depth + 1
    end
    writeFile("hud_compass.txt", table.concat(lines, "\n") .. "\n")
end
out("agendado: hud_compass.txt no próximo tick da bússola")
