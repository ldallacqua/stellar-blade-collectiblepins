-- Pure-Lua test of the world-transition lifecycle in main.lua, run through the dev channel.
-- Touches no game object and registers no hook: it loads out\test\main.lua (NOT the running
-- mod) in an isolated environment where every UE4SS function is a fake and any other global
-- that is not plain Lua raises an error. The world, its clock and the callbacks are simulated.
-- Setup (from the repo root): copy CollectiblePins\scripts\*.lua to MOD\out\test\.
-- Output: OK/FALHOU lines in cmd_result.txt and the simulated log in out\test\lifecycle_log.txt.
local dir = outDir .. "test\\"

for _, f in ipairs({ "main.lua", "icons.lua", "ui.lua", "mappins.lua", "live.lua", "tracker.lua", "labels.lua", "savefile.lua" }) do
    local chunk, err = loadfile(dir .. f)
    out("compila", f, chunk and "ok" or ("ERRO " .. tostring(err)))
end

local ALLOWED = { string = 1, table = 1, math = 1, utf8 = 1, pairs = 1, ipairs = 1, next = 1, type = 1,
    tostring = 1, tonumber = 1, select = 1, pcall = 1, xpcall = 1, error = 1, assert = 1,
    setmetatable = 1, getmetatable = 1, rawget = 1, rawset = 1, rawequal = 1, rawlen = 1,
    debug = 1, io = 1 }

local clock = { t = 1000.0 }
local fakeOs = setmetatable({
    time = function() return math.floor(clock.t) end,
    clock = function() return clock.t end,
}, { __index = os })

local logs = {}
local counts = { gpc = 0, gs = 0, engine = 0, attach = 0, live = 0, sfo = {} }

local function World(path, addr, real)
    return { path = path, addr = addr, real = real or 0, valid = true,
        IsValid = function(self) return self.valid end,
        GetAddress = function(self) return self.addr end,
        GetFullName = function(self) return "World " .. self.path .. "." .. self.path:match("([^/]+)$") end }
end
local valid = function() return true end
local vp = { IsValid = valid, World = nil }
local engine = { IsValid = valid, GameViewport = vp, GetFName = function() return { ToString = function() return "GameEngine" end } end }
local pc = { IsValid = valid, Pawn = { IsValid = valid } }
local GS = {
    GetRealTimeSeconds = function(_, w) counts.gs = counts.gs + 1; return w.real end,
    GetPlayerController = function() counts.gpc = counts.gpc + 1; return pc end,
}
local missing = { ["/Game/Art/UI/Texture/Item/Icon_Can_s.Icon_Can_s"] = true }
local function fakeSFO(path)
    if path == "/Script/Engine.Default__GameplayStatics" then return GS end
    if path:find("^/Game/Art/UI/Texture/") then
        counts.sfo[path] = (counts.sfo[path] or 0) + 1
        if missing[path] then return nil end
        return { IsValid = valid, path = path }
    end
    return { IsValid = valid }
end

local hooks, loops, shared = {}, {}, nil
local function reg(name) return function(f) hooks[name] = f end end
local db = {
    markers = { { id = "a", world = "WasteLandA", x = 0, y = 0, z = 0 }, { id = "b", world = "Xion", x = 0, y = 0, z = 0 } },
    worlds = { ["/Game/Lobby/Lobby"] = "LobbyWorld",
        ["/Game/Art/BG/WorldMap/E03_WasteLand_P/E03_WasteLand_P"] = "WasteLandA",
        ["/Game/Art/BG/WorldMap/E02_Xion_P/E02_Xion_P"] = "Xion" },
}

local env = {}
local stubs = {
    ["collect_db.lua"] = db,
    ["labels.lua"] = { name = function() return "x" end, category = function() return "document" end,
        word = function() return "x" end, color = function() return { 1, 1, 1 } end },
    ["tracker.lua"] = { install = function() end, applySave = function() return 0, "" end,
        contextSaves = function() return {} end, scanList = function() return 0, "", false end,
        isDone = function() return false end, isOff = function() return false end },
    ["savefile.lua"] = { watcher = function() return { tick = function() end, poke = function() end, ok = function() return true end } end },
    ["ui.lua"] = { install = function(s) shared = s end, attach = function() counts.attach = counts.attach + 1; return true end,
        resetWorld = function() end, hasTick = function() return true end },
    ["mappins.lua"] = { install = function() end, attach = function() end, resetWorld = function() end },
    ["live.lua"] = { init = function() return true end, reset = function() end, tick = function() counts.live = counts.live + 1 end },
}
env.os = fakeOs
env.print = function(s) logs[#logs + 1] = s end
env.dofile = function(path)
    local name = path:match("([^\\/]+)$")
    if name == "icons.lua" then return assert(loadfile(dir .. "icons.lua", "t", env))() end
    local s = stubs[name]
    if not s then error("dofile inesperado: " .. tostring(name)) end
    return s
end
env.StaticFindObject = fakeSFO
env.FindFirstOf = function(c) counts.engine = counts.engine + 1; return c == "Engine" and engine or nil end
env.FindAllOf = function() return {} end
env.RegisterLoadMapPreHook = reg("pre")
env.RegisterLoadMapPostHook = reg("post")
env.RegisterInitGameStatePreHook = reg("igsPre")
env.RegisterInitGameStatePostHook = reg("igsPost")
env.LoopAsync = function(ms, f) loops[#loops + 1] = { ms = ms, f = f } end
env.ExecuteInGameThread = function(f) f() end
env.RegisterKeyBind = function() end
env.Key = { F6 = 1, F7 = 2 }
setmetatable(env, { __index = function(_, k)
    if ALLOWED[k] then return _G[k] end
    error("global bloqueada no teste: " .. tostring(k), 2)
end })

local chunk, cerr = loadfile(dir .. "main.lua", "t", env)
if not chunk then out("FALHOU", "main.lua não compila: " .. tostring(cerr)); return end
local okRun, runErr = pcall(chunk)
if not okRun then out("FALHOU", "main.lua não carregou: " .. tostring(runErr)); return end

local function check(name, cond) out(cond and "OK  " or "FALHOU", name) end
local function hasLog(s) for _, l in ipairs(logs) do if l:find(s, 1, true) then return true end end return false end
local function upv(f, name)
    for i = 1, 80 do local n, v = debug.getupvalue(f, i); if not n then return nil end; if n == name then return v end end
end
local function loading() return upv(shared.worldReady, "mapLoading") end
local observer, liveLoop
for _, l in ipairs(loops) do
    if l.ms == 1000 and not observer then observer = l.f end
    if l.ms == 250 then liveLoop = l.f end -- reserva da leitura ao vivo (jogo pausado)
end
check("laços registrados", observer ~= nil and liveLoop ~= nil and shared ~= nil)
local function observe(dt, w, dreal)
    clock.t = clock.t + (dt or 0)
    if w then w.real = w.real + (dreal or dt or 0) end
    observer()
end

-- 1. Início no Lobby.
local lobby = World("/Game/Lobby/Lobby", 0x1000, 30)
vp.World = lobby
observe(1, lobby)
check("Lobby reconhecido", hasLog("mundo: /Game/Lobby/Lobby -> LobbyWorld (0 marcadores)"))
check("sem trava no início", loading() == false)

-- 2. Continuar: LoadMap pre, sem LoadMap post (bug do UE4SS).
hooks.pre()
check("pre liga a trava", loading() == true and hasLog("ciclo: #1 LoadMap pre"))
local gpc0, attach0, live0, gs0 = counts.gpc, counts.attach, counts.live, counts.gs
liveLoop()
observe(1, lobby, 0) -- dentro do LoadMap: mundo antigo ainda no viewport, relógio parado
observe(1, lobby, 0)
check("mundo antigo parado não destrava", loading() == true)
vp.World = nil
observe(1)
check("viewport vazio registrado", hasLog("ciclo: #1 viewport sem mundo"))
local ta = World("/Game/Art/BG/WorldMap/E03_WasteLand_P/E03_WasteLand_P", 0x2000, 0)
vp.World = ta
hooks.igsPre(); hooks.igsPost()
check("InitGameState registrado na mesma troca", hasLog("ciclo: #1 InitGameState pre") and hasLog("ciclo: #1 InitGameState post"))
observe(1, ta, 0) -- BeginPlay dentro do LoadMap: relógio em 0
observe(1, ta, 0)
check("relógio parado não destrava", loading() == true)
observe(1, ta, 1.0) -- LoadMap voltou, o mundo anda
check("1 s de tick ainda não destrava", loading() == true)
observe(1, ta, 1.1)
check("2 s de tick destravam", loading() == false)
check("registra que o post não veio", hasLog("LoadMap post não veio"))
check("nada do mundo lido durante a troca", counts.gpc == gpc0 and counts.attach == attach0 and counts.live == live0)
check("relógio lido durante a troca", counts.gs > gs0)
observe(1, ta)
check("Terras Áridas reconhecida", hasLog("-> WasteLandA (1 marcadores)") and hasLog("ciclo: #1 mundo reconhecido"))
for _ = 1, 9 do observe(1, ta) end
check("bússola presa de novo", counts.attach > attach0)
check("worldReady volta", shared.worldReady() == true)
liveLoop()
check("leitura ao vivo volta", counts.live > live0)
-- Caminho principal: o tick da bússola chama shared.gameTick; a reserva só entra quando ele para.
local lv = counts.live
clock.t = clock.t + 0.05; shared.gameTick(clock.t)
check("tick do jogo respeita 0,1 s", counts.live == lv)
clock.t = clock.t + 0.06; shared.gameTick(clock.t)
check("tick do jogo lê depois de 0,1 s", counts.live == lv + 1)
liveLoop()
check("reserva não lê com o tick do jogo ativo", counts.live == lv + 1)
clock.t = clock.t + 1.1; liveLoop()
check("reserva lê com o tick do jogo parado", counts.live == lv + 2)

-- 3. Um LoadMap post sozinho não destrava; mundo novo no mesmo endereço recomeça a conta.
hooks.pre()
local lvT = counts.live
clock.t = clock.t + 5; shared.gameTick(clock.t); liveLoop()
check("tick do jogo e reserva não leem durante a troca", counts.live == lvT)
hooks.post()
check("post sozinho não destrava", loading() == true and hasLog("ciclo: #2 LoadMap post"))
observe(1, ta, 0) -- mundo antigo, relógio alto e parado
local ta2 = World(ta.path, 0x2000, 0)
vp.World = ta2
observe(1, ta2, 0)
observe(1, ta2, 1.5)
check("relógio que volta recomeça a conta", loading() == true)
observe(1, ta2, 1.0)
check("destrava no mesmo endereço", loading() == false and hasLog("LoadMap post veio"))
observe(1, ta2)

-- 4. Mundo que troca sem nenhum callback.
local xion = World("/Game/Art/BG/WorldMap/E02_Xion_P/E02_Xion_P", 0x3000, 5)
vp.World = xion
observe(1, xion)
check("troca sem aviso liga a trava", loading() == true and hasLog("ciclo: #3 mundo trocou sem aviso"))
observe(1, xion); observe(1, xion); observe(1, xion)
check("troca sem aviso destrava", loading() == false)
observe(1, xion)
check("Xion reconhecida", hasLog("-> Xion (1 marcadores)"))

-- 5. Mundo que some sem aviso.
vp.World = nil
observe(1)
check("mundo que some liga a trava", loading() == true and hasLog("ciclo: #4 mundo sumiu sem aviso"))
vp.World = xion
observe(1, xion); observe(1, xion); observe(1, xion)
check("mesmo mundo andando destrava", loading() == false)
observe(1, xion)

-- 6. Erros no laço e limite de linhas.
check("nenhum erro ao conferir o mundo", not hasLog("erro ao conferir"))
local n = 0
for _, l in ipairs(logs) do if l:find("ciclo:", 1, true) then n = n + 1 end end
check("linhas de ciclo dentro do limite (" .. n .. ")", n > 0 and n < 150)

-- 7. icons.resetWorld: esquece as texturas achadas, mantém as que faltaram.
local icons = shared.icons
local SENT = "/Game/Art/UI/Texture/Album/Icons/Icon_Document.Icon_Document"
local CAN = "/Game/Art/UI/Texture/Item/Icon_Can_s.Icon_Can_s"
check("ícones ligam", icons.ready() == true)
icons.texture("can")
local s1, c1 = counts.sfo[SENT] or 0, counts.sfo[CAN] or 0
icons.texture("document"); icons.texture("can")
check("ícones guardados no mesmo mundo", counts.sfo[SENT] == s1 and counts.sfo[CAN] == c1)
icons.resetWorld()
check("ícones ligam de novo depois da troca", icons.ready() == true)
icons.texture("can")
check("textura achada é procurada de novo", (counts.sfo[SENT] or 0) > s1)
check("textura que faltou não é procurada de novo", (counts.sfo[CAN] or 0) == c1)

-- 8. mappins.lua real: gancho do Tick do mapa conferido em cada mundo, registrado de novo só
-- se a função mudou de endereço; dois ganchos no mesmo quadro rodam uma vez. Usa um _G falso
-- para não tocar nos globais do mod que está rodando.
local fakeG = {}
local mapRegs, menuOpen, tickAddr, readyCalls = 0, false, 0x10, 0
local menuWidget = { IsValid = valid, GetClass = function() return { GetFName = function()
    return { ToString = function() return "WB_GameMenu_Master_C" end } end } end }
local menv = setmetatable({
    _G = fakeG, os = fakeOs, print = env.print,
    StaticFindObject = function(path)
        if path:find(":Tick$") then return { IsValid = valid, GetAddress = function() return tickAddr end } end
        if path == "/Script/UMG.Default__WidgetBlueprintLibrary" then
            return { GetAllWidgetsOfClass = function(_, _, outT) if menuOpen then outT[1] = { get = function() return menuWidget end } end end }
        end
        return { IsValid = valid }
    end,
    RegisterHook = function() mapRegs = mapRegs + 1 end,
}, getmetatable(env))
local mp = assert(loadfile(dir .. "mappins.lua", "t", menv))()
mp.install({ log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) .. "\n" end,
    worldReady = function() readyCalls = readyCalls + 1; return false end })
mp.attach(pc)
check("mapa: sem menu, sem gancho", mapRegs == 0)
menuOpen = true
mp.attach(pc)
check("mapa: gancho no primeiro menu", mapRegs == 1 and fakeG.COLLECTIBLEPINS_MAP_HOOKED == 0x10)
mp.attach(pc)
mp.resetWorld(); mp.attach(pc)
check("mapa: mesmo endereço depois da troca, sem gancho novo", mapRegs == 1)
tickAddr = 0x20
mp.resetWorld(); mp.attach(pc)
check("mapa: endereço novo, gancho registrado de novo", mapRegs == 2 and fakeG.COLLECTIBLEPINS_MAP_HOOKED == 0x20
    and hasLog("mudou de endereço"))
fakeG.COLLECTIBLEPINS_MAP_TICK({}); fakeG.COLLECTIBLEPINS_MAP_TICK({})
check("mapa: dois ganchos no mesmo quadro rodam uma vez", readyCalls == 1)
clock.t = clock.t + 0.01
fakeG.COLLECTIBLEPINS_MAP_TICK({})
check("mapa: quadro seguinte roda", readyCalls == 2)

writeFile("test\\lifecycle_log.txt", table.concat(logs, ""))
out("log simulado", #logs, "linhas em out\\test\\lifecycle_log.txt")
