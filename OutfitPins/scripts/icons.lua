-- OutfitPins icons: os ícones do próprio jogo para cada categoria (decisão do usuário,
-- 2026-12-06: "use os icones do proprio game primeiro").
--
-- Só texturas que o jogo mantém carregadas o tempo todo num mundo (ícones do scan, do álbum e dos
-- pinos do mapa; vistas com devcmds/probe_icons.lua sem o mapa ter sido aberto). Nada de
-- LoadAsset. StaticFindObject num caminho que não existe trava a tela ~0,4 s, então:
--   * primeiro um caminho-sentinela; se ele faltar, nada de ícones (ficam os losangos) e só se
--     tenta de novo daqui a RETRY_EVERY s, no máximo MAX_TRIES vezes por sessão;
--   * cada caminho é procurado uma vez só (o resultado, achado ou não, fica guardado).
-- Usar só de dentro de um Tick (a bússola e o mapa chamam daqui ao montar os widgets).
-- Os widgets que usam a textura guardam referência a ela, então o jogo não a descarta.
local M = {}

local BASE = "/Game/Art/UI/Texture/"
local SENTINEL = "Item/Scan/scan_can"
local RETRY_EVERY, MAX_TRIES = 60, 3

-- Fundo de cada marcador: quadrado arredondado branco, pintado de escuro.
M.TILE = "HUD/WhiteRoundBox"
M.TILE_COLOR = { R = 0.0, G = 0.0, B = 0.02, A = 0.72 }

local BY_CAT = {
    outfit = "Album/Icons/Icon_Character",
    can = "Item/Scan/scan_can",
    memory = "Album/Icons/Icon_Memory",
    document = "Album/Icons/Icon_Document",
    passcode = "Album/Icons/Icon_Passcode_Owend",
    exospine = "Item/Scan/scan_exospine",
    gear = "Item/Scan/scan_gear",
    bodycore = "Item/Scan/scan_core",
    betacore = "Item/Scan/scan_core",
    weaponcore = "Item/Scan/scan_core",
    dronecore = "Item/Scan/scan_core",
    tumblercore = "Item/Scan/scan_core",
    box = "Map/Pin/Icon_Pin_Box",
    chest = "Map/Pin/Icon_Pin_Puzzle",
}
M.BY_CAT = BY_CAT

-- Estes já têm cor própria (azul dos pinos do mapa): pintar por cima mistura as cores.
local NATIVE = { box = true, chest = true }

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

-- true se os ícones podem ser usados agora. Barato depois da primeira vez.
function M.ready()
    if ok then return true end
    if ok == false and (tries >= MAX_TRIES or os.clock() - lastTry < RETRY_EVERY) then return false end
    tries, lastTry = tries + 1, os.clock()
    cache[SENTINEL] = nil
    if find(SENTINEL) then
        ok = true
        local missing = {}
        for _, rel in pairs(BY_CAT) do if not find(rel) and not missing[rel] then missing[rel] = true end end
        if not find(M.TILE) then missing[M.TILE] = true end
        local list = {}
        for rel in pairs(missing) do list[#list + 1] = rel end
        log("ícones do jogo: ligados%s", #list > 0 and (" (faltando: " .. table.concat(list, ", ") .. ")") or "")
    else
        ok = false
        log("ícones do jogo: não carregados (tentativa %d de %d), ficam os losangos", tries, MAX_TRIES)
    end
    return ok
end

-- Textura da categoria, ou nil (aí vale o losango colorido).
function M.texture(cat)
    if not ok then return nil end
    local rel = BY_CAT[cat] or BY_CAT.outfit
    return find(rel)
end

function M.tile()
    if not ok then return nil end
    return find(M.TILE)
end

-- Cor para pintar o ícone: a da categoria, ou branco para os que têm cor própria.
function M.tint(cat, color)
    if NATIVE[cat] then return { R = 1, G = 1, B = 1, A = 1 } end
    return { R = color[1], G = color[2], B = color[3], A = 1 }
end

return M
