-- CollectiblePins icons: os ícones do próprio jogo para cada categoria (decisão do usuário,
-- 2026-12-06: "use os icones do proprio game primeiro"). Só o ícone, sem fundo (pedido do
-- usuário no mesmo dia), então só texturas de ícone branco sobre transparente (pintadas com a
-- cor da categoria) ou os pinos azuis do próprio mapa (sem pintar). Os ícones scan_* têm um
-- quadrado preto embutido e ficam só como reserva.
--
-- Só texturas que o jogo mantém carregadas o tempo todo num mundo (vistas com
-- devcmds/probe_icons.lua sem o mapa ter sido aberto). Nada de LoadAsset. StaticFindObject num
-- caminho que não existe trava a tela ~0,4 s, e mesmo num que existe a primeira busca da
-- sessão custa 20-200 ms (a segunda, ~0: devcmds/probe_find_cost.lua). Então:
--   * primeiro um caminho-sentinela; se ele faltar, nada de ícones (ficam os losangos) e só se
--     tenta de novo daqui a RETRY_EVERY s, no máximo MAX_TRIES vezes por sessão;
--   * main.lua aquece (prefetch) todas as categorias na tela de carregamento (InitGameState
--     post), onde um engasgo não se vê, menos as de LATE, que ainda não existem ali; e de novo as
--     do mundo quando ele é reconhecido (as já aquecidas custam ~0; Icon_Can_s, 240 ms, só na
--     primeira entrada da sessão). Depois a bússola e o mapa só pegam o resultado (antes, as 11
--     buscas caíam na montagem da bússola, ~0,4 s já com você jogando);
--   * cada caminho é procurado uma vez só (o resultado, achado ou não, fica guardado).
-- Usar só de dentro de um Tick (a bússola e o mapa chamam daqui ao montar os widgets).
-- Os widgets que usam a textura guardam referência a ela, então o jogo não a descarta.
local M = {}

local BASE = "/Game/Art/UI/Texture/"
local SENTINEL = "Album/Icons/Icon_Document"
local RETRY_EVERY, MAX_TRIES = 60, 3

-- Categoria -> texturas, na ordem de preferência (a segunda só se a primeira faltar).
local BY_CAT = {
    outfit = { "Album/Icons/Icon_Character" },
    can = { "Item/Icon_Can_s", "Item/Scan/scan_can" },
    memory = { "Album/Icons/Icon_Memory" },
    document = { "Album/Icons/Icon_Document" },
    passcode = { "Album/Icons/Icon_Passcode_Owend" },
    exospine = { "Equip/ExospineFocus", "Item/Scan/scan_exospine" },
    gear = { "Equip/GearFocus", "Item/Scan/scan_gear" },
    bodycore = { "WorkShop/DroneCore_Tree", "Item/Scan/scan_core" },
    betacore = { "WorkShop/DroneCore_Tree", "Item/Scan/scan_core" },
    weaponcore = { "WorkShop/DroneCore_Tree", "Item/Scan/scan_core" },
    dronecore = { "WorkShop/DroneCore_Tree", "Item/Scan/scan_core" },
    tumblercore = { "WorkShop/DroneCore_Tree", "Item/Scan/scan_core" },
    photo = { "PhotoMode/Icons/Icon_PhotoChallenge", "PhotoMode/Icons/Icon_Camera" },
    box = { "Map/Pin/Icon_Pin_Box" },
    chest = { "Map/Pin/Icon_Pin_Puzzle" },
}
M.BY_CAT = BY_CAT

-- Quanto do quadrado da textura o desenho ocupa (maior lado, 0..1), medido em screenshots com
-- devcmds/preview_icons.lua (2026-12-06). Serve para todos ficarem do mesmo tamanho visível.
local FIT = {
    ["Album/Icons/Icon_Character"] = 0.63,
    ["Item/Icon_Can_s"] = 0.70,
    ["Album/Icons/Icon_Memory"] = 0.68,
    ["Album/Icons/Icon_Document"] = 0.65,
    ["Album/Icons/Icon_Passcode_Owend"] = 0.47,
    ["Equip/ExospineFocus"] = 0.75,
    ["Equip/GearFocus"] = 0.68,
    ["WorkShop/DroneCore_Tree"] = 0.87,
    ["Map/Pin/Icon_Pin_Box"] = 0.47,
    ["PhotoMode/Icons/Icon_PhotoChallenge"] = 0.70, -- estimado; medir com devcmds/preview_icons.lua
    ["PhotoMode/Icons/Icon_Camera"] = 0.70,
    ["Map/Pin/Icon_Pin_Puzzle"] = 0.42,
    ["Item/Scan/scan_can"] = 1.0, -- os scan_* são um quadrado preto cheio
    ["Item/Scan/scan_exospine"] = 1.0,
    ["Item/Scan/scan_gear"] = 1.0,
    ["Item/Scan/scan_core"] = 1.0,
}
-- Tamanho visível de todo ícone, como fração do tamanho-base do pino.
M.VISIBLE = 0.68

-- Estes já têm cor própria (azul dos pinos do mapa): pintar por cima mistura as cores.
local NATIVE = { ["Map/Pin/Icon_Pin_Box"] = true, ["Map/Pin/Icon_Pin_Puzzle"] = true }

local cache = {}       -- caminho relativo -> textura | false
local ok = nil         -- nil: ainda não tentou; true: ícones ligados; false: sem ícones
local tries, lastTry = 0, -math.huge
local log = function() end

function M.setLog(f) log = f or log end

local function find(rel)
    local v = cache[rel]
    if v == nil then
        local short = rel:match("([%w_]+)$")
        local t = StaticFindObject(BASE .. rel .. "." .. short)
        v = (t and t:IsValid()) and t or false
        cache[rel] = v
    end
    if v and not v:IsValid() then cache[rel] = nil; return nil end
    return v or nil
end

-- Primeira textura disponível da categoria: (textura, caminho) ou nil. Uma reserva ou a falta
-- de ícone vai para o log uma vez por categoria.
local noted = {}
local function pick(cat)
    local list = BY_CAT[cat] or BY_CAT.outfit
    for i, rel in ipairs(list) do
        local t = find(rel)
        if t then
            if i > 1 and not noted[cat] then noted[cat] = true; log("ícone de %s: usa %s", cat, rel) end
            return t, rel
        end
    end
    if not noted[cat] then noted[cat] = true; log("ícone de %s: nenhum (fica o losango)", cat) end
    return nil
end

-- Aquecimento: a primeira opção de cada categoria em cats ({ [cat] = true }) é procurada uma
-- vez, sem guardar nada. Se o sentinela ainda não estiver carregado, para aí (no máximo uma
-- busca perdida, ~0,4 s, ainda no carregamento), e tudo segue como sem o aquecimento.
local function fullPath(rel) return BASE .. rel .. "." .. rel:match("([%w_]+)$") end
-- Texturas que só existem depois que o mundo carrega (não estão na tela de carregamento). Uma
-- busca que falha percorre todos os objetos (~120-230 ms), e a primeira que acha um objeto
-- carregado tarde custa quase o mesmo (Icon_Can_s: 240 ms; as que já existem no carregamento,
-- ~18 ms). Rodada C7, 2026-12-06. Por isso o aquecimento do carregamento pula estas.
local LATE = { ["Item/Icon_Can_s"] = true }

-- Devolve: caminhos procurados (com o sentinela), quantos existiam, e uma nota para o log com os
-- que faltaram ou passaram de 5 ms. early = true pula as texturas de LATE.
function M.prefetch(cats, early)
    if ok == false then return 0, 0, "ícones desligados" end
    cats = cats or BY_CAT
    local s = StaticFindObject(fullPath(SENTINEL))
    if not (s and s:IsValid()) then return 1, 0, "sentinela falta" end
    local n, found, seen, notes = 1, 1, { [SENTINEL] = true }, {}
    for cat in pairs(cats) do
        local rel = (BY_CAT[cat] or BY_CAT.outfit)[1]
        if not seen[rel] and not (early and LATE[rel]) then
            seen[rel] = true
            n = n + 1
            local t0 = os.clock()
            local t = StaticFindObject(fullPath(rel))
            local dt = os.clock() - t0
            local short = rel:match("([%w_]+)$")
            if t and t:IsValid() then
                found = found + 1
                if dt > 0.005 then notes[#notes + 1] = string.format("%s %.0f ms", short, dt * 1000) end
            else
                notes[#notes + 1] = short .. " falta"
            end
        end
    end
    return n, found, table.concat(notes, ", ")
end

-- true se os ícones podem ser usados agora. Barato depois da primeira vez.
function M.ready()
    if ok then return true end
    if ok == false and (tries >= MAX_TRIES or os.clock() - lastTry < RETRY_EVERY) then return false end
    tries, lastTry = tries + 1, os.clock()
    cache[SENTINEL] = nil
    if find(SENTINEL) then
        ok = true
        log("ícones do jogo: ligados (cada categoria é procurada quando aparece pela primeira vez)")
    else
        ok = false
        log("ícones do jogo: não carregados (tentativa %d de %d), ficam os losangos", tries, MAX_TRIES)
    end
    return ok
end

-- Troca de mapa: uma textura guardada pode ser coletada junto com o mundo antigo (o HUD que a
-- segurava some), e até IsValid() num objeto já liberado derruba o UE4SS. Esquece as achadas
-- (achar de novo um caminho que existe custa ~0) e volta a conferir o sentinela no mundo novo.
-- As que faltaram continuam marcadas, para não pagar de novo ~0,4 s por caminho.
-- Só Lua: pode ser chamada de qualquer callback.
function M.resetWorld()
    for rel, v in pairs(cache) do
        if v then cache[rel] = nil end
    end
    if ok then ok, tries, lastTry = nil, 0, -math.huge end
end

-- Textura da categoria, ou nil (aí vale o losango colorido).
function M.texture(cat)
    if not ok then return nil end
    return (pick(cat))
end

-- Fator de tamanho do widget para que o desenho tenha VISIBLE do tamanho-base.
function M.scale(cat)
    if not ok then return 1 end
    local _, rel = pick(cat)
    return M.VISIBLE / (rel and FIT[rel] or 0.68)
end

-- Cor para pintar o ícone: a da categoria, ou branco para os que têm cor própria.
function M.tint(cat, color)
    local rel = ok and select(2, pick(cat))
    if rel and NATIVE[rel] then return { R = 1, G = 1, B = 1, A = 1 } end
    return { R = color[1], G = color[2], B = color[3], A = 1 }
end

return M
