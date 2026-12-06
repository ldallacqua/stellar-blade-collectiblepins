-- Read-only and conservative (generic property reads crashed UE4SS): with the map open, walk
-- WB_Map_Set and print each widget's class, name, visibility, render transform and slot
-- layout; list property names/types of the map widget and of one icon, reading values only
-- for plain numeric/bool/name properties.
local p = getPc()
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

local function layout(w)
    local s = ""
    pcall(function() s = s .. " vis=" .. tostring(w:GetVisibility()) end)
    pcall(function()
        local r = w.RenderTransform
        if r.Translation.X ~= 0 or r.Translation.Y ~= 0 or r.Scale.X ~= 1 or r.Angle ~= 0 then
            s = s .. string.format(" rt=(%.1f,%.1f s%.3f a%.1f)", r.Translation.X, r.Translation.Y, r.Scale.X, r.Angle)
        end
    end)
    pcall(function()
        local sl = w.Slot
        if not (sl and sl:IsValid()) then return end
        local sc = cname(sl)
        if sc == "CanvasPanelSlot" then
            local a, b = sl:GetPosition(), sl:GetSize()
            s = s .. string.format(" canvas pos=(%.1f,%.1f) size=(%.1f,%.1f)", a.X, a.Y, b.X, b.Y)
        elseif sc == "OverlaySlot" then
            local pd = sl.Padding
            if pd.Left ~= 0 or pd.Top ~= 0 or pd.Right ~= 0 or pd.Bottom ~= 0 then
                s = s .. string.format(" pad=(%.1f,%.1f,%.1f,%.1f)", pd.Left, pd.Top, pd.Right, pd.Bottom)
            end
        else
            s = s .. " [" .. sc .. "]"
        end
    end)
    pcall(function()
        if cname(w) == "Image" then
            local b = w.Brush
            s = s .. string.format(" img=%.0fx%.0f", b.ImageSize.X, b.ImageSize.Y)
        end
    end)
    return s
end

local SAFE = { FloatProperty = 1, IntProperty = 1, BoolProperty = 1, NameProperty = 1, ByteProperty = 1, EnumProperty = 1, DoubleProperty = 1, UInt32Property = 1 }
local function props(o, label)
    local parts = {}
    pcall(function()
        o:GetClass():ForEachProperty(function(pr)
            local n, t = pr:GetFName():ToString(), pr:GetClass():GetFName():ToString()
            local v = ""
            if SAFE[t] then
                local ok, x = pcall(function() return o[n] end)
                if ok then
                    if type(x) == "userdata" then pcall(function() x = x:ToString() end) end
                    v = "=" .. tostring(x)
                end
            end
            parts[#parts + 1] = n .. ":" .. t:gsub("Property", "") .. v
        end)
    end)
    out(label, table.concat(parts, "  "))
end

local map = find(menu, "WB_Map_Set", 0)
out("map", map and map:GetFullName() or "nil")
if not map then return end
props(map, "MAPPROPS")

local lines, icons = {}, 0
local function walk(w, depth)
    if depth > 9 or not (w and w:IsValid()) then return end
    local c, n = cname(w), w:GetFName():ToString()
    if c == "WB_Map_Icon_C" then
        icons = icons + 1
        local l = layout(w)
        if l:find("vis=[034]") and icons <= 40 then lines[#lines + 1] = string.rep(" ", depth) .. n .. l end
        return
    end
    lines[#lines + 1] = string.rep(" ", depth) .. c .. " " .. n .. layout(w)
    for _, k in ipairs(children(w)) do walk(k, depth + 1) end
end
walk(find(map, "CanvasPanel_Master", 0), 0)
for _, l in ipairs(lines) do out(l) end
out("icons total", icons)

local pool = find(map, "Overlay_Pool", 0)
if pool then
    for _, k in ipairs(pool:GetAllChildren()) do
        local w = unwrap(k)
        local vis = "1"; pcall(function() vis = tostring(w:GetVisibility()) end)
        if vis ~= "1" and vis ~= "2" then props(w, "ICONPROPS " .. w:GetFName():ToString()); break end
    end
end
local l = p.Pawn:K2_GetActorLocation()
out("player", string.format("%.0f %.0f %.0f", l.X, l.Y, l.Z), string.format("yaw %.1f", p:GetControlRotation().Yaw))
