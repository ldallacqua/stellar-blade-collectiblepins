-- Reads the in-memory save one step at a time. Each step is logged to out/probe.txt before
-- it runs, so after a crash the last START line names the culprit.
local function note(s)
    local f = io.open(outDir .. "probe.txt", "a"); f:write(s .. "\n"); f:close()
end
local function step(name, fn)
    note("START " .. name)
    local ok, r = pcall(fn)
    note((ok and "OK " or "ERR ") .. name .. ": " .. tostring(r))
    out(name, ok, tostring(r))
    return ok, r
end
local function s(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    if ok then return r end
    return tostring(v)
end

os.remove(outDir .. "probe.txt")
local saves = {}
step("FindAllOf", function()
    local l = FindAllOf("SBSaveGame") or {}
    local names = {}
    for _, o in ipairs(l) do names[#names + 1] = o:GetFullName(); saves[#saves + 1] = o end
    return #l .. " | " .. table.concat(names, " ; ")
end)
for i, sg in ipairs(saves) do
    local p = "sg" .. i .. " "
    local isCdo = sg:GetFullName():find("Default__") ~= nil
    step(p .. "cdo?", function() return isCdo end)
    if not isCdo then
        step(p .. "SaveFileVersion", function() return sg.SaveFileVersion end)
        step(p .. "AchievementList num", function() return sg.SBAchievement.AchievementList:GetArrayNum() end)
        step(p .. "Achievement first 3", function()
            local t, n = {}, 0
            sg.SBAchievement.AchievementList:ForEach(function(_, e)
                n = n + 1
                if n <= 3 then t[#t + 1] = s(e:get().AchievementAlias) .. "=" .. tostring(e:get().bCompleted) end
            end)
            return n .. " " .. table.concat(t, ",")
        end)
        step(p .. "DataMap_SBItem type", function() local m = sg.DataMap_SBItem; return type(m) .. " " .. tostring(m) end)
        step(p .. "DataMap_SBItem count", function()
            local n = 0
            sg.DataMap_SBItem:ForEach(function() n = n + 1 end)
            return n
        end)
        step(p .. "DataMap_SBItem keys", function()
            local t = {}
            sg.DataMap_SBItem:ForEach(function(k) t[#t + 1] = s(k:get()) end)
            return table.concat(t, ",")
        end)
        step(p .. "Inventory num", function()
            local t = {}
            sg.DataMap_SBItem:ForEach(function(_, v) t[#t + 1] = v:get().Inventory:GetArrayNum() end)
            return table.concat(t, ",")
        end)
        step(p .. "Inventory first 3", function()
            local t = {}
            sg.DataMap_SBItem:ForEach(function(_, v)
                local n = 0
                v:get().Inventory:ForEach(function(_, it) n = n + 1; if n <= 3 then t[#t + 1] = s(it:get().ItemAlias) end end)
            end)
            return table.concat(t, ",")
        end)
        step(p .. "DataMap_SBEnv count", function()
            local n = 0
            sg.DataMap_SBEnv:ForEach(function() n = n + 1 end)
            return n
        end)
    end
end
note("DONE")
