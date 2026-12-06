-- Read-only: with the game's world map open, list the widgets on screen and walk the map
-- widget's tree (class, name, canvas slot position/size, image texture) so we can find the
-- map image and how it is panned and zoomed.
local p = getPc()
local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local uw = StaticFindObject("/Script/UMG.UserWidget")
local top = {}
wbl:GetAllWidgetsOfClass(p, top, uw, true)
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local function cname(o) return o:GetClass():GetFName():ToString() end

local lines, count = {}, 0
local function slotInfo(w)
    local s = ""
    pcall(function()
        local sl = w.Slot
        if sl and sl:IsValid() then
            local sc = cname(sl)
            s = " [" .. sc
            if sc == "CanvasPanelSlot" then
                local pos, size = sl:GetPosition(), sl:GetSize()
                s = s .. string.format(" pos=%.0f,%.0f size=%.0f,%.0f", pos.X, pos.Y, size.X, size.Y)
            end
            s = s .. "]"
        end
    end)
    pcall(function()
        local rt = w.RenderTransform
        if rt.Translation.X ~= 0 or rt.Translation.Y ~= 0 or rt.Scale.X ~= 1 then
            s = s .. string.format(" rt=(%.0f,%.0f x%.2f)", rt.Translation.X, rt.Translation.Y, rt.Scale.X)
        end
    end)
    pcall(function()
        if cname(w) == "Image" or w:IsA("/Script/UMG.Image") then
            local ro = w.Brush.ResourceObject
            local isz = w.Brush.ImageSize
            s = s .. string.format(" img=%s %.0fx%.0f", (ro and ro:IsValid()) and ro:GetFName():ToString() or "nil", isz.X, isz.Y)
        end
    end)
    pcall(function() s = s .. " vis=" .. tostring(w:GetVisibility()) end)
    return s
end

local function walk(w, depth)
    if count > 400 or depth > 14 or not (w and w:IsValid()) then return end
    count = count + 1
    lines[#lines + 1] = string.rep("  ", depth) .. cname(w) .. " " .. w:GetFName():ToString() .. slotInfo(w)
    local kids = {}
    pcall(function()
        local tree = w.WidgetTree
        if tree and tree:IsValid() and tree.RootWidget and tree.RootWidget:IsValid() then kids[#kids + 1] = tree.RootWidget end
    end)
    pcall(function()
        local arr = w:GetAllChildren()
        for _, c in ipairs(arr) do kids[#kids + 1] = unwrap(c) end
    end)
    pcall(function()
        local c = w:GetContent()
        if c and c:IsValid() then kids[#kids + 1] = c end
    end)
    for _, c in ipairs(kids) do walk(c, depth + 1) end
end

for _, v in ipairs(top) do
    local w = unwrap(v)
    if w and w:IsValid() then
        out("TOP", cname(w), w:GetFName():ToString(), "inViewport=" .. tostring(w:IsInViewport()))
        local n = cname(w)
        if not (n:find("^WB_MainHUD") or n:find("^WB_HUDPostRoot") or n:find("^WB_Theater") or n:find("^WB_SequencePostRoot")) then walk(w, 1) end
    end
end
for _, l in ipairs(lines) do out(l) end
