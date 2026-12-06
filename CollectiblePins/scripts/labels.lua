-- CollectiblePins labels: nome em português e cor de cada categoria, e o texto de cada marcador.
-- Os nomes dos itens e registros vêm prontos no collect_db.lua (lidos uma vez das tabelas de
-- texto do jogo, no idioma dele). Nada de chamar funções de texto do jogo durante o jogo.
local M = {}

-- Cores próximas da legenda do mapa da web que o usuário mandou. O rosa das roupas é o de
-- sempre (o usuário gostou). Valores lineares do UMG. Revisão de UI (docs/UI-REVIEW.md, P1-5):
-- vermelho é a cor de alerta do jogo, então a lata é coral; o pen drive não pode ser azul como
-- os pins nativos de caixa e baú; núcleo de arma e módulo tumbler ficavam perto do rosa.
M.CATS = {
    outfit      = { word = "Roupa",                color = { 1.00, 0.45, 0.78 } },
    can         = { word = "Lata",                 color = { 1.00, 0.20, 0.11 } },
    memory      = { word = "Pen drive",            color = { 0.52, 0.86, 1.00 } },
    document    = { word = "Documento",            color = { 0.35, 0.90, 0.45 } },
    passcode    = { word = "Senha",                color = { 0.95, 0.30, 0.95 } },
    exospine    = { word = "Exospine",             color = { 0.65, 0.40, 1.00 } },
    gear        = { word = "Equipamento",          color = { 1.00, 0.80, 0.20 } },
    bodycore    = { word = "Núcleo corporal",      color = { 1.00, 0.55, 0.15 } },
    betacore    = { word = "Núcleo beta",          color = { 0.20, 0.75, 0.80 } },
    weaponcore  = { word = "Núcleo de arma",       color = { 0.80, 0.82, 0.95 } },
    dronecore   = { word = "Módulo de drone",      color = { 1.00, 0.95, 0.30 } },
    tumblercore = { word = "Módulo do cantil",     color = { 1.00, 0.37, 0.25 } },
    photo       = { word = "Desafio de foto",      color = { 0.70, 1.00, 0.30 } },
    chest       = { word = "Baú",                  color = { 0.25, 0.85, 0.70 } },
    box         = { word = "Caixa de suprimentos", color = { 0.80, 0.45, 0.30 } },
}
local DEFAULT = M.CATS.box

-- O banco antigo (outfit_db.lua) não tem categoria: tudo nele é roupa.
function M.category(m) return m.cat or "outfit" end
function M.word(cat) return (M.CATS[cat] or DEFAULT).word end
function M.color(cat) return (M.CATS[cat] or DEFAULT).color end

local KIND_WORD = { memory = "Pen drive", document = "Documento", passcode = "Senha" }

local function itemName(item)
    local n = item.name or ""
    if n == "" then return nil end
    -- "Padrão de Design: X" -> "X" (receita de roupa)
    if item.cat == "Recipe" or (item.alias or ""):find("^DesignPattern_") then n = n:gsub("^[^:]+:%s*", "") end
    return n
end

local function plus(n, extra)
    if extra > 0 then return n .. string.format(" (+%d)", extra) end
    return n
end

-- Item carregado por um inimigo (drone de tesouro, chefe): "<item> · <inimigo>".
local function byEnemy(m, n)
    if m.enemy and m.enemy ~= "" then return n .. " · " .. m.enemy end
    return n
end

-- tracker: has(alias) e hasAch(ach), para mostrar primeiro o que ainda falta.
function M.name(m, tracker)
    local cat = M.category(m)
    local word = M.word(cat)

    -- Registros: "Pen drive: <título>". O título de uma senha É a própria senha: mostrar seria
    -- entregar o código antes de achar o corpo, então senha aparece só como "Senha".
    if m.records and #m.records > 0 then
        local pending = {}
        for _, r in ipairs(m.records) do
            if not (tracker and tracker.hasAch(r.ach)) then pending[#pending + 1] = r end
        end
        if #pending == 0 then pending[1] = m.records[1] end
        local function recLabel(r)
            local kw = KIND_WORD[r.kind] or word
            if r.kind ~= "passcode" and r.title and r.title ~= "" then return kw .. ": " .. r.title end
            return kw
        end
        local n, used = recLabel(pending[1]), 1
        -- Corpo com senha e pen drive: "Senha + Pen drive: <título>".
        if pending[1].kind == "passcode" and pending[2] and pending[2].kind ~= "passcode" then
            n, used = n .. " + " .. recLabel(pending[2]), 2
        end
        return byEnemy(m, plus(n, #pending - used))
    end

    if m.nier then return "Lata NieR" end
    if cat == "box" or cat == "chest" then return word end

    -- Itens: o primeiro item único que ainda falta, e quantos outros faltam.
    local first, extra = nil, 0
    for _, it in ipairs(m.items or {}) do
        if it.unique ~= false and not (tracker and (tracker.has(it.alias) or tracker.has(it.equip))) then
            if not first then first = it else extra = extra + 1 end
        end
    end
    first = first or (m.items and m.items[1])
    local n = first and itemName(first) or nil
    if not n then return byEnemy(m, word) end
    if cat == "can" then n = "Lata: " .. n end
    return byEnemy(m, plus(n, extra))
end

return M
