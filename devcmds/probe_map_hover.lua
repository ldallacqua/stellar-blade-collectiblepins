-- Read-only, runs once on the next map Tick (wraps _G.COLLECTIBLEPINS_MAP_TICK, then restores it).
-- Goal: learn how the game's own map icons do hover (cursor position, hovered icon, sound) so our
-- pins can show their label on hover and play the same sound. Writes out\map_hover.txt.
-- Safe reads only: class/function/property NAMES, object properties, a few typed fields
-- (generic value dumps crashed the game once, see probe_map3).
local orig = _G.COLLECTIBLEPINS_MAP_TICK
local PAT = { "hover", "cursor", "focus", "select", "sound", "tooltip", "info", "near", "pointer", "mouse", "click", "pin", "detail", "desc", "name" }
local lines = {}
local function add(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end lines[#lines + 1] = table.concat(t, " ") end
local function unwrap(v) local ok, r = pcall(function() return v:get() end); if ok and r then return r end; return v end
local function cname(o) local ok, s = pcall(function() return o:GetClass():GetFName():ToString() end); return ok and s or "?" end
local function match(n) n = n:lower(); for _, p in ipairs(PAT) do if n:find(p, 1, true) then return true end end return false end

local function listClass(label, obj)
    local cls = obj:GetClass()
    local depth = 0
    while cls and cls:IsValid() and depth < 6 do
        local cn = cls:GetFName():ToString()
        if cn == "UserWidget" or cn == "Widget" or cn == "Object" then break end
        local fns, props = {}, {}
        pcall(function() cls:ForEachFunction(function(f) local n = f:GetFName():ToString(); if match(n) then fns[#fns + 1] = n end end) end)
        pcall(function()
            cls:ForEachProperty(function(p)
                local n = p:GetFName():ToString()
                local pc = p:GetClass():GetFName():ToString()
                local extra = ""
                if pc == "ObjectProperty" then
                    pcall(function() extra = ":" .. p:GetPropertyClass():GetFName():ToString() end)
                end
                if match(n) or extra:find("Sound") then props[#props + 1] = n .. "(" .. pc .. extra .. ")" end
            end)
        end)
        add(label, "class", cn, "| fns:", table.concat(fns, ", "))
        add(label, "class", cn, "| props:", table.concat(props, ", "))
        cls = cls:GetSuperStruct()
        depth = depth + 1
    end
end

local function soundProps(label, obj)
    local cls = obj:GetClass()
    pcall(function()
        cls:ForEachProperty(function(p)
            if p:GetClass():GetFName():ToString() ~= "ObjectProperty" then return end
            local ok, pcn = pcall(function() return p:GetPropertyClass():GetFName():ToString() end)
            if not (ok and pcn:find("Sound")) then return end
            local n = p:GetFName():ToString()
            local v = obj[n]
            add(label, "sound prop", n, v and v:IsValid() and v:GetFullName() or "nil")
        end)
    end)
end

local function tree(w, depth, maxDepth)
    if depth > maxDepth or not (w and w:IsValid()) then return end
    local c = cname(w)
    local s = string.rep("  ", depth) .. c .. " " .. w:GetFName():ToString()
    pcall(function() s = s .. " vis=" .. tostring(w:GetVisibility()) end)
    if c == "Button" then
        pcall(function()
            local st = w.WidgetStyle
            local h, p = st.HoveredSlateSound.ResourceObject, st.PressedSlateSound.ResourceObject
            s = s .. " hoverSound=" .. (h and h:IsValid() and h:GetFullName() or "nil") .. " pressSound=" .. (p and p:IsValid() and p:GetFullName() or "nil")
        end)
    end
    add(s)
    local kids = {}
    pcall(function() local t = w.WidgetTree; if t and t:IsValid() and t.RootWidget and t.RootWidget:IsValid() then kids[#kids + 1] = t.RootWidget end end)
    pcall(function() for i = 0, w:GetChildrenCount() - 1 do kids[#kids + 1] = w:GetChildAt(i) end end)
    pcall(function() local k = w:GetContent(); if k and k:IsValid() then kids[#kids + 1] = k end end)
    for _, k in ipairs(kids) do tree(k, depth + 1, maxDepth) end
end

local function probe(map)
    add("map", map:GetFullName())
    listClass("map", map)
    soundProps("map", map)
    pcall(function()
        local pt = map.WB_Map_Pointer
        if pt and pt:IsValid() then
            add("pointer", pt:GetFullName())
            local r = pt.RenderTransform
            add("pointer rt", r.Translation.X, r.Translation.Y, "vis", pt:GetVisibility())
            listClass("pointer", pt)
            soundProps("pointer", pt)
            tree(pt, 0, 4)
        end
    end)
    local act = map.Overlay_Active
    local icon
    if act and act:IsValid() then
        add("active icons", act:GetChildrenCount())
        for i = 0, act:GetChildrenCount() - 1 do
            local k = act:GetChildAt(i)
            if k and k:IsValid() and cname(k) == "WB_Map_Icon_C" and not icon then icon = k end
        end
    end
    if icon then
        add("icon", icon:GetFullName())
        listClass("icon", icon)
        soundProps("icon", icon)
        tree(icon, 0, 5)
    end
    writeFile("map_hover.txt", table.concat(lines, "\n") .. "\n")
    log("sonda do mapa: %d linhas em out\\map_hover.txt", #lines)
end

_G.COLLECTIBLEPINS_MAP_TICK = function(ctx)
    _G.COLLECTIBLEPINS_MAP_TICK = orig
    local ok, err = pcall(probe, unwrap(ctx))
    if not ok then writeFile("map_hover.txt", table.concat(lines, "\n") .. "\nERRO " .. tostring(err) .. "\n"); log("sonda do mapa: erro %s", tostring(err)) end
    if orig then orig(ctx) end
end
out("sonda instalada: abra o mapa")
