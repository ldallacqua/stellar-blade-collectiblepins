-- Read-only: map volumes (bounds per MapAlias) and the map widget's pan/zoom state together with
-- the transforms of its containers and of the player icon, to fit world -> map coordinates.
local p = getPc()
if not _G.OP_MAPVOLS then
    local t0 = os.clock()
    local vols = {}
    for _, v in ipairs(FindAllOf("SBWorldMapVolume") or {}) do
        local o, e = {}, {}
        local ok = pcall(function() v:GetActorBounds(false, o, e, false) end)
        local alias = "?"; pcall(function() alias = v.MapAlias:ToString() end)
        vols[#vols + 1] = string.format("%s origin=(%.0f,%.0f,%.0f) extent=(%.0f,%.0f,%.0f) ok=%s",
            alias, o.X or 0, o.Y or 0, o.Z or 0, e.X or 0, e.Y or 0, e.Z or 0, tostring(ok))
    end
    _G.OP_MAPVOLS = vols
    out("search ms", string.format("%.0f", (os.clock() - t0) * 1000))
end
for _, s in ipairs(_G.OP_MAPVOLS) do out("VOL", s) end

local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local function cname(o) return o:GetClass():GetFName():ToString() end
local menu
local top = {}
wbl:GetAllWidgetsOfClass(p, top, StaticFindObject("/Script/UMG.UserWidget"), true)
for _, v in ipairs(top) do local w = unwrap(v); if w:IsValid() and cname(w) == "WB_GameMenu_Master_C" then menu = w end end
if not menu then out("menu not open") return end
local function children(w)
    local kids = {}
    pcall(function() local t = w.WidgetTree; if t and t:IsValid() and t.RootWidget and t.RootWidget:IsValid() then kids[#kids + 1] = t.RootWidget end end)
    pcall(function() for _, k in ipairs(w:GetAllChildren()) do kids[#kids + 1] = unwrap(k) end end)
    pcall(function() local k = w:GetContent(); if k and k:IsValid() then kids[#kids + 1] = k end end)
    return kids
end
local function find(w, name, depth)
    if depth > 10 or not (w and w:IsValid()) then return nil end
    if w:GetFName():ToString() == name then return w end
    for _, k in ipairs(children(w)) do local r = find(k, name, depth + 1); if r then return r end end
    return nil
end
local map = find(menu, "WB_Map_Set", 0)
if not map then out("no map") return end
local function rt(w)
    local s = "rt=?"
    pcall(function() local r = w.RenderTransform; s = string.format("rt=(%.1f,%.1f s%.3f,%.3f a%.1f)", r.Translation.X, r.Translation.Y, r.Scale.X, r.Scale.Y, r.Angle) end)
    pcall(function() s = s .. " vis=" .. tostring(w:GetVisibility()) end)
    return s
end
local st = {}
for _, n in ipairs({ "CurrentSize", "NextSize", "ZoomLevel", "CurrentPosX", "CurrentPosY", "ImagePercentX", "ImagePercentY", "ImageSize", "MinBorderX", "MaxBorderX", "MinBorderY", "MaxBorderY", "IconOffSetX", "IconOffSetY" }) do
    local ok, v = pcall(function() return map[n] end)
    st[#st + 1] = n .. "=" .. (ok and tostring(v) or "?")
end
out("STATE", table.concat(st, " "), "alias=" .. map.MapAlias:ToString())
for _, n in ipairs({ "ScaleBox_Map", "Overlay_1", "Overlay_0", "Image_Map", "ScaleBox_Marker", "Overlay_70", "Overlay_Active", "WB_Map_Me", "WB_Map_Pointer" }) do
    local w = find(map, n, 0)
    if w then out("T", n, rt(w)) end
end
-- Active icons (visible, with a tag) and their transforms
local act = find(map, "Overlay_Active", 0)
if act then
    local i = 0
    for _, k in ipairs(act:GetAllChildren()) do
        local w = unwrap(k); i = i + 1
        local tag = "?"; pcall(function() tag = w.IconTag:ToString() end)
        if i <= 25 then out("ACTIVE", w:GetFName():ToString(), tag, rt(w)) end
    end
    out("active count", i)
end
local l = p.Pawn:K2_GetActorLocation()
out("player", string.format("%.0f %.0f %.0f", l.X, l.Y, l.Z), string.format("yaw %.1f", p:GetControlRotation().Yaw))
