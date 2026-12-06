-- Does GameInstance.SaveObjectManager keep the full save in memory all the time?
-- If yes, the mod can read the save whenever the game is idle instead of racing the ~20 s window
-- after a load (see ENGINE notes §7). Read-only. Aborts while the game is loading or saving.
-- Per entry: slot name, type, object name, inventory size, env entries, achievements.
local p = getPc()
if not p then out("ABORT: sem PlayerController"); return end
if #tracker.contextSaves() > 0 then out("ABORT: o jogo está carregando/gravando"); return end
local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local t0 = os.clock()
local gi = GS:GetGameInstance(p)
out("gi", gi and gi:IsValid() and gi:GetFullName() or "nil")
local mgr = gi.SaveObjectManager
out("mgr", mgr and mgr:IsValid() and mgr:GetFullName() or "nil")
if not (mgr and mgr:IsValid()) then return end
out("entries", mgr.SaveObjectList:GetArrayNum())
mgr.SaveObjectList:ForEach(function(i, e)
    local info = e:get()
    local sg = info.SaveGameObject
    local valid = sg and sg:IsValid()
    local inv, env, ach, achDone = -1, -1, -1, -1
    if valid then
        pcall(function() inv = 0; sg.DataMap_SBItem:ForEach(function(_, v) inv = inv + v:get().Inventory:GetArrayNum() end) end)
        pcall(function()
            env = 0
            sg.DataMap_SBEnv:ForEach(function(_, v)
                v:get().ZoneContainerList:ForEach(function(_, zc) env = env + zc:get().ZoneEnvStorageList:GetArrayNum() end)
            end)
        end)
        pcall(function()
            ach, achDone = 0, 0
            sg.SBAchievement.AchievementList:ForEach(function(_, a)
                ach = ach + 1
                if a:get().bCompleted then achDone = achDone + 1 end
            end)
        end)
    end
    local slot = "?"
    pcall(function() slot = info.SaveSlotName:ToString() end)
    out(i, "slot=" .. slot, "type=" .. tostring(info.SaveObjectType), valid and sg:GetFullName() or "invalid",
        "inv=" .. inv, "env=" .. env, "ach=" .. ach, "achDone=" .. achDone)
end)
out(string.format("tempo %.1f ms", (os.clock() - t0) * 1000))
