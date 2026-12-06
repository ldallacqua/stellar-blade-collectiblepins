-- Pure-Lua test of live.lua through the dev channel. Touches no game object and registers no
-- hook. It loads out\test\live.lua (and, if present, out\test\live_old.lua, the version before
-- 2026-12-06 that crashed in Terras Áridas) in a sandbox with fake actors.
-- Every object handed to live.lua is valid only during the tick in which it was returned, like
-- a game object that streaming may unload and GC may free afterwards. Touching one in a later
-- tick raises "objeto de outro tick", the test's stand-in for the UObject::IsUnreachable crash.
-- Setup: copy CollectiblePins\scripts\live.lua to MOD\out\test\ (and the old one as live_old.lua:
-- git show 6c9561a:CollectiblePins/scripts/live.lua > MOD\out\test\live_old.lua).
local dir = outDir .. "test\\"
local ALLOWED = { string = 1, table = 1, math = 1, pairs = 1, ipairs = 1, next = 1, type = 1,
    tostring = 1, tonumber = 1, select = 1, pcall = 1, error = 1, assert = 1, setmetatable = 1,
    getmetatable = 1, rawget = 1, rawset = 1, collectgarbage = 1 }

local function run(file)
    local clock = { t = 100.0 }
    local tickGen = 0
    local world = {}         -- addr -> actor record (what the engine still has)
    local changes, picked = {}, {}
    local touchedStale = nil

    local function name(s) return { ToString = function() return s end } end
    local function wrap(rec)
        local gen = tickGen
        local w = {}
        return setmetatable(w, { __index = function(_, k)
            if gen ~= tickGen then
                touchedStale = touchedStale or k
                error("objeto de outro tick: " .. tostring(k), 2)
            end
            if k == "IsValid" then return function() return world[rec.addr] == rec end end
            if k == "GetAddress" then return function() return rec.addr end end
            if k == "K2_GetActorLocation" then return function() return { X = rec.x, Y = rec.y, Z = rec.z } end end
            if k == "GetClass" then return function() return { GetFName = function() return name(rec.class) end } end end
            if k == "EnvSpawnAlias" then return name(rec.alias) end
            if k == "StateTagName" then return name(rec.state) end
            if k == "bHidden" then return rec.hidden or false end
            if k == "ShowInteractionRemainTime" then return rec.timer or 0 end
            if k == "Arguemnts" then
                return { ForEach = function(_, f) for i, d in ipairs(rec.args or {}) do f(i, { get = function() return name(d) end }) end end }
            end
            return nil
        end })
    end
    local ENV, ITEM = { kind = "env" }, { kind = "item" }
    local GS = { IsValid = function() return true end,
        GetAllActorsOfClass = function(_, _, class, out)
            local addrs = {}
            for addr, rec in pairs(world) do if rec.kind == class.kind then addrs[#addrs + 1] = addr end end
            table.sort(addrs)
            for _, addr in ipairs(addrs) do local w = wrap(world[addr]); out[#out + 1] = { get = function() return w end } end
        end }
    local function actor(addr, kind, alias, x, state)
        world[addr] = { addr = addr, kind = kind, alias = alias, x = x, y = 0, z = 0, state = state or "Off",
            class = kind == "item" and "BP_Item_Can_C" or "SBZoneEnvActor" }
        return world[addr]
    end
    local markers = { X1 = { { id = "X1" } }, X2 = { { id = "X2" } } }
    for i = 1, 100 do markers["F" .. i] = { { id = "F" .. i } } end
    local tracker = {
        markersFor = function(a) return markers[a] end,
        envStateOf = function() return nil end,
        isDone = function() return false end,
        liveChange = function(a, old, new) changes[#changes + 1] = a .. ":" .. old .. ">" .. new end,
        has = function(a) return picked[a] == true end,
        markLiveItem = function(a) picked[a] = true end,
    }
    local env = setmetatable({
        os = setmetatable({ clock = function() return clock.t end }, { __index = os }),
        StaticFindObject = function(path)
            if path:find("GameplayStatics") then return GS end
            if path:find("SBZoneEnvActor") then return setmetatable({ IsValid = function() return true end }, { __index = ENV }) end
            if path:find("SBItem") then return setmetatable({ IsValid = function() return true end }, { __index = ITEM }) end
        end,
    }, { __index = function(_, k)
        if ALLOWED[k] then return _G[k] end
        error("global bloqueada no teste: " .. tostring(k), 2)
    end })
    local chunk, err = loadfile(dir .. file, "t", env)
    if not chunk then return nil, "não compila: " .. tostring(err) end
    local live = chunk()
    local logs = {}
    live.init({ tracker = tracker, log = function(f, ...) logs[#logs + 1] = string.format(f, ...) end,
        markers = { { cat = "can", world = "WasteLandA" } } })

    local player = { x = 0 }
    local function tick(dt)
        clock.t = clock.t + (dt or 0.1)
        tickGen = tickGen + 1
        local pawn = { IsValid = function() return true end,
            K2_GetActorLocation = function() return { X = player.x, Y = 0, Z = 0 } end }
        local ok, e = pcall(live.tick, { Pawn = pawn }, "WasteLandA")
        if not ok then error(e, 0) end
    end
    local function ticks(n) for _ = 1, n do tick(0.1) end end
    local results = {}
    local function check(n, c) results[#results + 1] = { n, c } end

    local ok, e = pcall(function()
        -- 1. Índice: X1 perto (1 m), X2 longe (300 m), um objeto que não é marcador.
        local a = actor(0x100, "env", "X1", 100)
        local b = actor(0x200, "env", "X2", 30000)
        actor(0x300, "env", "Outro", 500)
        ticks(10)
        check("indexa os marcadores carregados", #logs > 0 and logs[1]:find("2 marcadores", 1, true) ~= nil)
        -- 2. Mudança de estado perto de você.
        a.state = "On"
        ticks(8)
        check("vê a mudança de estado perto", changes[#changes] == "X1:Off>On")
        -- 3. X2 sai do streaming longe de você e é coletado; depois do reindex você vai (rápido,
        -- viagem rápida) até onde ele estava.
        world[0x200] = nil
        tick(5.0)
        ticks(2)
        player.x = 30000
        ticks(5)
        check("objeto descarregado longe não conta como pego", #changes == 1)
        -- 4. X1 é coletado e outro ator ocupa o mesmo endereço; você volta para perto dele.
        player.x = 0
        world[0x100] = nil
        actor(0x100, "env", "Outro2", 100)
        ticks(8)
        check("endereço reaproveitado: X1 conta como sumido perto", changes[#changes] == "X1:On>Sumiu")
        -- 5. Índice em várias passadas, com objetos saindo no meio.
        for i = 1, 100 do actor(0x1000 + i, "env", "F" .. i, 200000 + i) end
        tick(5.0)
        for i = 1, 100, 2 do world[0x1000 + i] = nil end
        ticks(20)
        check("índice em várias passadas sobrevive a objetos que saem", true)
        -- 6. Lata solta: oculta com a interação ativa perto de você.
        local can = actor(0x5000, "item", "can", 50)
        can.args = { "007" }
        ticks(12)
        can.hidden, can.timer = true, 0.3
        ticks(2)
        check("lata pega ao vivo", picked["Can_007"] == true)
        -- 7. A lata some de vez (coletada) e o laço continua.
        world[0x5000] = nil
        ticks(15)
        check("lata coletada não derruba", true)
        -- 8. Um marcador novo ocupa, entre duas listas, o endereço de um objeto que não é
        -- marcador: o reindex de endereços novos não o vê, a releitura completa (60 s) sim.
        markers.X3 = { { id = "X3" } }
        world[0x300] = nil
        local x3 = actor(0x300, "env", "X3", 200)
        tick(61.0)
        ticks(25)
        x3.state = "On"
        ticks(8)
        check("marcador novo em endereço reaproveitado é lido na releitura completa", changes[#changes] == "X3:Off>On")
        -- 9. Longe de tudo, com o índice em dia, a lista de atores sai só no reindex (5 s).
        player.x = 10000000
        ticks(60)
        local s0 = live.stats and live.stats().envLists
        ticks(100)
        local s1 = live.stats and live.stats().envLists
        check("longe de tudo: no máximo 3 listas de atores em 10 s" .. (s0 and string.format(" (%d)", s1 - s0) or " (versão sem contagem)"),
            s0 == nil or s1 - s0 <= 3)
    end)
    if not ok then results[#results + 1] = { "ERRO: " .. tostring(e), false } end
    return results, touchedStale, logs
end

for _, file in ipairs({ "live.lua", "live_old.lua" }) do
    local f = io.open(dir .. file, "r")
    if f then
        f:close()
        local results, stale, logs = run(file)
        if not results then out("FALHOU", file, stale)
        else
            local fails = 0
            for _, r in ipairs(results) do
                if not r[2] then fails = fails + 1 end
                out(file, r[2] and "OK  " or "FALHOU", r[1])
            end
            out(file, "usou objeto de outro tick:", stale and ("sim (" .. stale .. ")") or "não", "falhas:", fails)
            if logs[#logs] then out(file, "último log:", logs[#logs]) end
        end
    end
end
