-- Read-only: properties of the map widget and its icons, and the transforms of the containers.
local p = getPc()
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local function cname(o) return o:GetClass():GetFName():ToString() end
local mapCls = StaticFindObject("/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C")
local found = {}
local map
local top = {}
wbl:GetAllWidgetsOfClass(p, top, StaticFindObject("/Script/UMG.UserWidget"), false)
for _, v in ipairs(top) do local w = unwrap(v); if w:IsValid() and cname(w) == "WB_GameMenu_Map_C" then map = w end end
out("map", map and map:GetFullName() or "nil", "class", map and map:GetClass():GetFullName() or "")
if not map then return end

local function val(o, name, ptype)
    local ok, v = pcall(function() return o[name] end)
    if not ok then return "?" end
    if type(v) ~= "userdata" then return tostring(v) end
    local s
    pcall(function() s = string.format("(%.1f,%.1f)", v.X, v.Y) end)
    if s then pcall(function() s = string.format("(%.1f,%.1f,%.1f)", v.X, v.Y, v.Z) end) return s end
    pcall(function() s = v:ToString() end)
    if s then return s end
    pcall(function() if v:IsValid() then s = v:GetFName():ToString() end end)
    pcall(function() if not s then s = "#" .. tostring(v:GetArrayNum()) end end)
    return s or tostring(v)
end
local function props(o, label, max)
    local c = o:GetClass()
    local parts = {}
    pcall(function()
        c:ForEachProperty(function(pr)
            local n, t = pr:GetFName():ToString(), pr:GetClass():GetFName():ToString()
            if not t:find("Delegate") then parts[#parts + 1] = n .. ":" .. t:gsub("Property", "") .. "=" .. val(o, n, t) end
        end)
    end)
    out(label, cname(o), table.concat(parts, "  "):sub(1, max or 3000))
end
local fn = {}
pcall(function() map:GetClass():ForEachFunction(function(f) fn[#fn + 1] = f:GetFName():ToString() end) end)
out("map funcs", table.concat(fn, ","):sub(1, 1500))
props(map, "MAP", 4000)

local function rt(w)
    local s = ""
    pcall(function()
        local r = w.RenderTransform
        s = string.format("rt=(%.1f,%.1f s%.3f,%.3f)", r.Translation.X, r.Translation.Y, r.Scale.X, r.Scale.Y)
    end)
    pcall(function()
        local sl = w.Slot
        local sc = cname(sl)
        if sc == "OverlaySlot" then local pd = sl.Padding; s = s .. string.format(" pad=(%.1f,%.1f,%.1f,%.1f) h=%s v=%s", pd.Left, pd.Top, pd.Right, pd.Bottom, tostring(sl.HorizontalAlignment), tostring(sl.VerticalAlignment))
        elseif sc == "CanvasPanelSlot" then local a, b = sl:GetPosition(), sl:GetSize(); s = s .. string.format(" cpos=(%.1f,%.1f) csize=(%.1f,%.1f)", a.X, a.Y, b.X, b.Y) end
    end)
    return s
end
-- Container chain
local function find(w, name, depth)
    if depth > 12 or not (w and w:IsValid()) then return nil end
    if w:GetFName():ToString() == name then return w end
    local r
    pcall(function() local t = w.WidgetTree; if t and t:IsValid() then r = r or find(t.RootWidget, name, depth + 1) end end)
    pcall(function() for _, k in ipairs(w:GetAllChildren()) do r = r or find(unwrap(k), name, depth + 1) end end)
    pcall(function() local k = w:GetContent(); if k and k:IsValid() then r = r or find(k, name, depth + 1) end end)
    return r
end
for _, n in ipairs({ "CanvasPanel_Master", "ScaleBox_Map", "Overlay_1", "Overlay_0", "Image_Map", "ScaleBox_Marker", "Overlay_70", "Overlay_Pool" }) do
    local w = find(map, n, 0)
    if w then
        local extra = ""
        pcall(function() local b = w.Brush; extra = string.format(" brush=%s %.0fx%.0f", b.ResourceObject:GetFName():ToString(), b.ImageSize.X, b.ImageSize.Y) end)
        out("C", n, cname(w), rt(w), extra)
    end
end
-- Icons
local pool = find(map, "Overlay_Pool", 0)
local i = 0
if pool then
    for _, k in ipairs(pool:GetAllChildren()) do
        local w = unwrap(k)
        i = i + 1
        local vis = "?"; pcall(function() vis = tostring(w:GetVisibility()) end)
        if vis ~= "1" and vis ~= "2" then
            out("ICON", w:GetFName():ToString(), "vis=" .. vis, rt(w))
            if i <= 3 then props(w, "  iconprops", 2500) end
        end
    end
end
out("pool size", i)
local pawn = p.Pawn
local l = pawn:K2_GetActorLocation()
out("player", string.format("%.0f %.0f %.0f", l.X, l.Y, l.Z), "yaw", string.format("%.1f", p:GetControlRotation().Yaw))
