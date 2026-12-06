-- FrameProbe: dev-only UE4SS mod that measures the game's frame time with the same code as
-- CollectiblePins (perf.lua, copied next to this file by tools/debug/perf-ab.ps1). It does nothing
-- else, so a run with CollectiblePins disabled gives the baseline for an A/B comparison.
-- Output: UE4SS.log lines "[FrameProbe] desempenho ..." and Mods\FrameProbe\out\perf.tsv.
-- The tag (first line of out\perf.txt) labels the run.
--
-- It hooks the same per-frame Ticks as CollectiblePins: the player character's Blueprint
-- ReceiveTick and, with the game menu open, the map widget's Tick. Same safety rules as the mod:
-- no blind StaticFindObject (a missing path freezes the game ~0.4 s), one function passed to
-- ExecuteInGameThread for the whole session, no game object kept between calls.
local TAG = "[FrameProbe]"
local scriptDir = debug.getinfo(1, "S").source:match("^@?(.*[\\/])") or ".\\"
local outDir = scriptDir .. "..\\out\\"
local function log(fmt, ...) print(string.format(TAG .. " " .. fmt .. "\n", ...)) end

local perf = dofile(scriptDir .. "perf.lua")
local worldLabel = "?"
perf.init({ log = log, outDir = outDir, force = true, worldName = function() return worldLabel end })

local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local WBL = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
local UW = StaticFindObject("/Script/UMG.UserWidget")
local MAP_TICK = "/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C:Tick"
local engine = nil
local hooked = {}               -- function path -> true
local tried = {}                -- function path -> false when missing
local mapHooked = false
local topOut = {}

local function unwrap(v)
    local ok, r = pcall(function() return v:get() end)
    if ok and r then return r end
    return v
end

-- In the 3-hour soak of 2026-12-06 (run C5) this mod's Lua heap grew by its whole allocation rate
-- (~72 KB/s, to 476 MB) while CollectiblePins, hooking the same Tick with the same perf.lua, stayed
-- at 5-14 MB. One full collection ten minutes after the first measured frame tells retention (the
-- heap stays) from a collector that never got to run (it drops to ~1 MB). It costs one frame, once;
-- the log line says how long.
local heapCheckAt, heapChecked = nil, false
local function heapCheck()
    if heapChecked then return end
    if not heapCheckAt then heapCheckAt = os.clock() + 600 end -- ten minutes after the first frame
    if os.clock() < heapCheckAt then return end
    heapChecked = true
    local before, t0 = collectgarbage("count") or 0, os.clock()
    collectgarbage("collect")
    log("heap: %.0f KB -> %.0f KB after a full collection (%.1f ms)", before, collectgarbage("count") or 0,
        (os.clock() - t0) * 1000)
end

local function hookPath(fpath, src)
    if hooked[fpath] or tried[fpath] == false then return end
    local f = StaticFindObject(fpath)
    if not (f and f:IsValid()) then tried[fpath] = false; return end
    RegisterHook(fpath, function() perf.frame(src); heapCheck() end)
    hooked[fpath] = true
    log("medindo frames pelo Tick de %s", fpath)
end

local function attach()
    if not engine then
        local e = FindFirstOf("Engine") -- once: ~0.4 s, before the measurements start
        if e and e:IsValid() then engine = e else return end
    end
    local vp = engine.GameViewport
    if not (vp and vp:IsValid()) then return end
    local w = vp.World
    if not (w and w:IsValid()) then return end
    local name = w:GetFullName():match("^World%s+[^%.]+%.(.+)$")
    if name then worldLabel = name end
    local pc = GS:GetPlayerController(w, 0)
    if not (pc and pc:IsValid()) then return end
    local pawn = pc.Pawn
    if pawn and pawn:IsValid() then
        local path = pawn:GetClass():GetFullName():match("^%S+%s+(.+)$")
        if path and path:find("^/Game/") then hookPath(path .. ":ReceiveTick", "jogo") end
    end
    if not mapHooked then
        for i = #topOut, 1, -1 do topOut[i] = nil end
        WBL:GetAllWidgetsOfClass(pc, topOut, UW, true)
        for _, v in ipairs(topOut) do
            local wd = unwrap(v)
            if wd and wd:IsValid() and wd:GetClass():GetFName():ToString() == "WB_GameMenu_Master_C" then
                mapHooked = true
                hookPath(MAP_TICK, "mapa")
                break
            end
        end
    end
end

-- The first ExecuteInGameThread of a mod adds a ProcessEvent callback without any lock (UE4SS
-- v3.0.1); from the LoopAsync thread that can reallocate the list while the game thread walks it
-- (crash on 2026-12-06, docs/HISTORY.md #26). The first call is made here, on the game thread,
-- from InitGameState; nothing else runs before it.
local ready = false
local function noop() end
local function prime()
    if ready then return end
    ExecuteInGameThread(noop)
    ready = true
end
RegisterInitGameStatePreHook(prime)
RegisterInitGameStatePostHook(prime)

local busy = false
local function attachOnce() -- the same function every time (ExecuteInGameThread keeps each one)
    pcall(attach)
    busy = false
end
LoopAsync(1000, function()
    if mapHooked and next(hooked) then return true end -- both Ticks hooked: stop looking
    if busy or not ready then return false end
    busy = true
    ExecuteInGameThread(attachOnce)
    return false
end)
log("carregado")
