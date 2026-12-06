-- CollectiblePins ui: bússola de colecionáveis feita com widgets UMG dentro do HUD do próprio jogo
-- (WB_MainHUD_Master_C). Some junto com o HUD em menus e cenas. Cada pino é o ícone do próprio
-- jogo para a categoria (icons.lua), na cor da categoria (labels.lua), só o ícone, sem fundo.
-- Cada ícone é escalado para ter o mesmo tamanho visível (icons.scale). Sem os ícones, um
-- quadrado colorido.
-- Custo (docs/PERFORMANCE.md): a cada ~33 ms, umas dez leituras do jogo (mundo, controle, HUD,
-- rotação da câmera) e só os setters do que mudou; a cada 100 ms, a posição da personagem e da
-- câmera, a distância e a escolha dos quatro mais perto (só Lua, sobre a lista do que falta,
-- refeita quando o tracker muda). Nada de varrer todos os objetos do jogo, a não ser para achar
-- o HUD uma vez (e de novo se ele sumir).
local M = {}

local HUD_CLASS = "WB_MainHUD_Master_C"
-- Visual da revisão de UI (docs/UI-REVIEW.md): placa escura atrás de tudo (o céu claro de Terras
-- Áridas apagava o texto branco), texto off-white, ciano como acento (o do jogo), nome à esquerda
-- e distância à direita em posições fixas, fonte dos menus do jogo. Cores lineares do UMG.
local PINK = { R = 1.0, G = 0.45, B = 0.78, A = 1.0 }
local INK = { R = 0.888, G = 0.921, B = 0.956, A = 1.0 }
local DIM = { R = 0.397, G = 0.503, B = 0.584, A = 1.0 }
local CYAN = { R = 0.078, G = 0.578, B = 0.791, A = 1.0 }
local CYAN_LINE = { R = 0.078, G = 0.578, B = 0.791, A = 0.55 }
local AMBER = { R = 1.0, G = 0.434, B = 0.015, A = 1.0 }
local PLATE = { R = 0.002, G = 0.004, B = 0.009, A = 0.78 }
local STRIP = { R = 0.0, G = 0.0, B = 0.0, A = 0.40 }
local SHADOW = { R = 0.0, G = 0.0, B = 0.0, A = 0.90 }

-- Geometria em unidades de 1080p (multiplicadas por K), y a partir do topo, x a partir do centro.
local PLATE_W, PLATE_H, PLATE_Y = 460, 84, 36
local ROW_NAME, ROW_STRIP, ROW_SUM = 58, 84, 106
local MARGIN = 16
local STRIP_W, STRIP_H = 404, 16
-- Caracteres; mais que isso é cortado com reticências. Com 29 ("Document: The Xion #2 · drone")
-- o nome já encostava na distância ("50 m") na caixa da bússola.
local NAME_MAX = 26
local NEAR_M = 25   -- distância em âmbar abaixo disso
-- A bússola do próprio jogo (WB_MainHUD_TrackCompass, com um objetivo rastreado) fica no topo,
-- centralizada, de y≈50 a ≈168 nestas unidades (padding 100 e altura 236 em 4K). Enquanto ela
-- aparece, a nossa desce para baixo dela.
local GAME_COMPASS_DROP = 140
-- Fontes do jogo (compostas; o alfabeto latino delas é Rajdhani, a fonte dos menus, com os
-- acentos do português). Sem elas, fica a Roboto padrão.
local FONT_MAIN, FONT_SUB = "/Game/Art/Font/Bold.Bold", "/Game/Art/Font/Mideum.Mideum"
-- Pinos: tamanho-base (o mais perto e os outros); o desenho ocupa icons.VISIBLE disso.
local PIN_NEAR, PIN_OTHER = 30, 22
local SQUARE = 0.6 -- quadrado colorido (sem ícones), em relação ao tamanho-base

local state
local hudw, W
local nextFind, nextPc = 0, 0
-- Tabela de saída da busca do HUD, reaproveitada: o UE4SS v3.0.1 guarda para sempre a tabela de
-- saída de cada chamada, com o que ele pôs nela (veja live.lua).
local hudOut = {}
local pc
local uid = 0
local ktl, wll
local errCount = 0

-- Trechos raros medidos por perf.lua (com out/perf.txt): nomes com dois-pontos ficam fora do
-- total do mod e aparecem nos engasgos (a montagem da bússola custa ~0,45 s na entrada).
local function mark(name, t0)
    local P = state and state.perf
    if P then P.mark(name, os.clock() - t0) end
end

local function new(path, name)
    uid = uid + 1
    local c = StaticFindObject(path)
    return StaticConstructObject(c, hudw.WidgetTree, FName(string.format("CollectiblePins_%s_%d_%d", name, os.time() % 100000, uid)))
end

local function place(slot, anchorX, alignX, alignY)
    slot:SetAnchors({ Minimum = { X = anchorX, Y = 0 }, Maximum = { X = anchorX, Y = 0 } })
    slot:SetAlignment({ X = alignX, Y = alignY })
end

-- Fontes do jogo, procuradas uma vez (o caminho existe: são as do menu e do HUD).
local fonts = {}
local function gameFont(path)
    if fonts[path] == nil then
        local f = StaticFindObject(path)
        fonts[path] = (f and f:IsValid()) and f or false
        if state and state.log then state.log("fonte %s: %s", path, fonts[path] and "ok" or "não achada (Roboto)") end
    end
    return fonts[path] or nil
end

local K = 1 -- escala (veja build)

local function addText(parent, size, color, anchorX, alignX, fontPath)
    local tb = new("/Script/UMG.TextBlock", "Text")
    -- Antes de entrar na tela, para valer na construção do widget.
    local font = fontPath and gameFont(fontPath)
    if font then
        tb.Font.FontObject = font
        tb.Font.TypefaceFontName = FName("Default")
    end
    tb.Font.Size = size
    tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    -- Sombra só vertical, como a do texto do jogo (a diagonal parecia uma cópia borrada).
    tb:SetShadowOffset({ X = 0, Y = 2 * K })
    tb:SetShadowColorAndOpacity(SHADOW)
    tb:SetVisibility(3)
    local slot = parent:AddChildToCanvas(tb)
    slot:SetAutoSize(true)
    place(slot, anchorX, alignX, 0.5)
    return { w = tb, slot = slot, shown = true, color = color }
end

local function setTextColor(e, color)
    if e.color ~= color then e.color = color; e.w:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end
end

local function addBox(parent, color, w, h, anchorX)
    local im = new("/Script/UMG.Image", "Box")
    im:SetColorAndOpacity(color)
    im:SetVisibility(3)
    local slot = parent:AddChildToCanvas(im)
    slot:SetAutoSize(false)
    slot:SetSize({ X = w, Y = h })
    place(slot, anchorX, 0.5, 0.5)
    return { w = im, slot = slot, shown = true }
end

local function show(e, on)
    if e.shown ~= on then e.shown = on; e.w:SetVisibility(on and 3 or 1) end
end

local function setText(e, s)
    if e.text ~= s then e.text = s; e.w:SetText(ktl:Conv_StringToText(s)) end
end

-- Ícone e cor da categoria; só chama o jogo quando a categoria daquele pino muda.
local function setCat(e, cat)
    if e.cat == cat then return end
    e.cat = cat
    local c = state.color and state.color(cat)
    local icons = state.icons
    local t0 = os.clock()
    local tex = icons and icons.ready() and icons.texture(cat)
    mark("bússola:ícones", t0)
    local size
    if tex then
        e.w:SetBrushFromTexture(tex, false)
        e.w:SetColorAndOpacity(c and icons.tint(cat, c) or PINK)
        size = e.base * icons.scale(cat)
    else
        e.w:SetColorAndOpacity(c and { R = c[1], G = c[2], B = c[3], A = 1.0 } or PINK)
        size = e.base * SQUARE
    end
    if e.size ~= size then e.size = size; e.slot:SetSize({ X = size, Y = size }) end
end

local function setPos(e, x, y)
    if not e.x or math.abs(e.x - x) > 0.5 or math.abs(e.y - y) > 0.5 then
        e.x, e.y = x, y
        e.slot:SetPosition({ X = x, Y = y })
    end
end

-- A bússola do jogo (filha do HUD). Guardada junto com W, que é refeito com o HUD; nil se não
-- existir nesta versão do HUD.
local function findGameCompass(canvas)
    local ok, ts = pcall(function() return hudw.WB_MainHUD_Track_Set end)
    if ok and ts and ts:IsValid() then return ts end
    local seen = 0
    local function walk(w, depth)
        if seen > 800 or depth > 6 or not (w and w:IsValid()) then return nil end
        seen = seen + 1
        if w:GetFName():ToString() == "WB_MainHUD_Track_Set" then return w end
        local okc, n = pcall(function() return w:GetChildrenCount() end)
        if okc and n then
            for i = 0, n - 1 do
                local r = walk(w:GetChildAt(i), depth + 1)
                if r then return r end
            end
        end
        return nil
    end
    return walk(canvas, 0)
end

-- Escala: os tamanhos acima são para 1080 de altura. A interface do jogo é feita para 4K
-- (escala 1.0 em 2160), então medimos a altura útil do HUD e escalamos tudo.
local function build(p)
    local t0 = os.clock()
    local vs, sc = wll:GetViewportSize(p), wll:GetViewportScale(p)
    K = (sc and sc > 0 and vs and vs.Y > 0) and (vs.Y / sc) / 1080 or 1
    local canvas = hudw.WidgetTree.RootWidget
    -- O mesmo HUD pode sobreviver à troca de mapa. Retira apenas um painel nosso antigo.
    for i = canvas:GetChildrenCount() - 1, 0, -1 do
        local child = canvas:GetChildAt(i)
        if child and child:IsValid() and child:GetFName():ToString():match("^CollectiblePins_Root_") then
            canvas:RemoveChildAt(i)
        end
    end
    local root = new("/Script/UMG.CanvasPanel", "Root")
    root:SetVisibility(3)
    local rs = canvas:AddChildToCanvas(root)
    rs:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
    rs:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    rs:SetZOrder(1000)
    mark("montar:raiz", t0); t0 = os.clock()
    W = { root = { w = root, slot = rs, shown = true }, pins = {}, drop = 0 }
    local function box(color, w, h, x, y)
        local b = addBox(root, color, w * K, h * K, 0.5)
        setPos(b, x * K, y * K)
        return b
    end
    local half, top, bottom = PLATE_W / 2, PLATE_Y, PLATE_Y + PLATE_H
    -- Placa atrás das três linhas, filete ciano no topo e cantoneiras (estáticos).
    box(PLATE, PLATE_W, PLATE_H, 0, PLATE_Y + PLATE_H / 2)
    box(CYAN, 96, 2, 0, top + 1)
    for _, sx in ipairs({ -1, 1 }) do
        box(CYAN_LINE, 10, 2, sx * (half - 5), top + 1)
        box(CYAN_LINE, 2, 10, sx * (half - 1), top + 5)
        box(CYAN_LINE, 10, 2, sx * (half - 5), bottom - 1)
        box(CYAN_LINE, 2, 10, sx * (half - 1), bottom - 5)
    end
    -- Faixa da direção, com marcas a 0, ±30, ±60 e ±90 graus.
    box(STRIP, STRIP_W, STRIP_H, 0, ROW_STRIP)
    W.half = STRIP_W / 2 - 8
    for j = -3, 3 do
        if j == 0 then box(INK, 2, 12, 0, ROW_STRIP) else box(CYAN_LINE, 1, 6, j / 3 * W.half, ROW_STRIP) end
    end
    mark("montar:caixas", t0); t0 = os.clock()
    -- Do mais longe para o mais perto: o pino 1 (o mais perto, maior) fica por cima.
    for i = 4, 1, -1 do
        local s = ((i == 1) and PIN_NEAR or PIN_OTHER) * K
        local pin = addBox(root, PINK, s * SQUARE, s * SQUARE, 0.5)
        pin.base = s
        W.pins[i] = pin
    end
    mark("montar:pinos", t0); t0 = os.clock()
    -- Setas nas pontas da faixa: o mais perto está atrás, daquele lado.
    W.left = addText(root, math.floor(22 * K), CYAN, 0.5, 0.5, FONT_MAIN)
    setPos(W.left, -(half - 12) * K, ROW_STRIP * K)
    setText(W.left, "‹")
    W.right = addText(root, math.floor(22 * K), CYAN, 0.5, 0.5, FONT_MAIN)
    setPos(W.right, (half - 12) * K, ROW_STRIP * K)
    setText(W.right, "›")
    -- Nome à esquerda e distância à direita, cada um preso à sua borda: nada recentraliza.
    W.label = addText(root, math.floor(22 * K), INK, 0.5, 0, FONT_MAIN)
    setPos(W.label, -(half - MARGIN) * K, ROW_NAME * K)
    W.dist = addText(root, math.floor(22 * K), CYAN, 0.5, 1, FONT_MAIN)
    setPos(W.dist, (half - MARGIN) * K, ROW_NAME * K)
    W.header = addText(root, math.floor(16 * K), DIM, 0.5, 0, FONT_SUB)
    setPos(W.header, -(half - MARGIN) * K, ROW_SUM * K)
    W.blocked = addText(root, math.floor(16 * K), DIM, 0.5, 1, FONT_SUB)
    setPos(W.blocked, (half - MARGIN) * K, ROW_SUM * K)
    mark("montar:textos", t0); t0 = os.clock()
    W.gameCompass = findGameCompass(canvas)
    mark("montar:bússola-do-jogo", t0)
    W.nextCompassCheck = 0
    if state.log then
        state.log("bússola do jogo: %s", W.gameCompass and "achada (a do mod desce quando ela aparece)" or "não achada")
    end
    _G.COLLECTIBLEPINS_UI_ROOT = root
end

-- O HUD do jogo é achado com WidgetBlueprintLibrary.GetAllWidgetsOfClass só entre os
-- widgets na tela (feito em C++ pelo jogo, barato), pelo nome da classe, e guardado.
-- FindAllOf do UE4SS travaria a tela ~400 ms, e procurar a classe pelo caminho
-- (StaticFindObject) custava ~200 ms na primeira vez de cada sessão. Procura de novo só se o
-- guardado deixar de existir, a cada 10 s no máximo.
local uwClass, wbl

-- Funções fixas para o pcall: uma closure nova por chamada é lixo a cada tick.
local function isInViewport(w) return w:IsInViewport() end
local function inViewport(w)
    local ok, v = pcall(isInViewport, w)
    return ok and v
end

-- Os itens da lista de saída vêm embrulhados (RemoteUnrealParam): o widget sai com :get().
local function getObj(v) return v:get() end
local function unwrap(v)
    local ok, r = pcall(getObj, v)
    if ok and r then return r end
    return v
end

-- O HUD sair da tela (cenas, menus) é conferido HUD_EVERY; a validade, a cada tick (os
-- widgets da bússola são filhos dele).
local HUD_EVERY = 0.25
local nextHud, hudOn = 0, false
local function findHud(p, now)
    if hudw and hudw:IsValid() then
        if now >= nextHud then nextHud = now + HUD_EVERY; hudOn = inViewport(hudw) end
        return hudOn
    end
    hudw, W, nextHud = nil, nil, 0
    if os.time() < nextFind then return false end
    nextFind = os.time() + 10
    local t0 = os.clock()
    for i = #hudOut, 1, -1 do hudOut[i] = nil end
    local found = hudOut
    wbl:GetAllWidgetsOfClass(p, found, uwClass, true)
    for _, v in ipairs(found) do
        local w = unwrap(v)
        if w and w:IsValid() and w:GetClass():GetFName():ToString() == HUD_CLASS then hudw = w; break end
    end
    for i = #hudOut, 1, -1 do hudOut[i] = nil end -- solta os embrulhos já (veja live.lua)
    mark("bússola:achar-hud", t0)
    if hudw and state.log then state.log("bússola presa ao HUD: %s", hudw:GetFName():ToString()) end
    if not hudw then return false end
    nextHud = now + HUD_EVERY
    hudOn = inViewport(hudw)
    return hudOn
end

local function getPc()
    if state.getPc then return state.getPc() end
    if pc and pc:IsValid() then return pc end
    pc = nil
    if os.time() < nextPc then return nil end
    nextPc = os.time() + 60
    pc = FindFirstOf("PlayerController")
    if pc and not pc:IsValid() then pc = nil end
    return pc
end

-- Distância em texto, com vírgula decimal. A chave (metros inteiros; acima de 1 km, décimos de
-- km, em negativo) muda exatamente quando o texto mudaria: o texto só é refeito então.
local function distKey(cm)
    local r = math.floor(cm / 100 + 0.5)
    if r < 1000 then return r end
    return -math.floor(cm / 10000 + 0.5)
end
local function distText(key)
    if key >= 0 then return string.format("%d m", key) end
    local t = -key
    return string.format(state.text("km"), t // 10, t % 10)
end

-- Corta nomes longos em NAME_MAX caracteres (UTF-8), com reticências.
local function u8len(s) return utf8.len(s) end
local function clip(s)
    local ok, n = pcall(u8len, s)
    if not ok or not n or n <= NAME_MAX then return s end
    local cut = utf8.offset(s, NAME_MAX)
    return s:sub(1, cut - 1) .. "…"
end

-- Com a bússola do jogo na tela, a nossa desce para baixo dela (confere duas vezes por segundo).
local function compassOn(gc) return gc:IsValid() and gc:IsVisible() end
local function avoidGameCompass(now)
    if now < W.nextCompassCheck then return end
    W.nextCompassCheck = now + 0.5
    local gc = W.gameCompass
    local on = false
    if gc then
        local ok, v = pcall(compassOn, gc)
        on = ok and v or false
    end
    local drop = on and GAME_COMPASS_DROP or 0
    if drop ~= W.drop then
        W.drop = drop
        W.root.slot:SetOffsets({ Left = 0, Top = drop * K, Right = 0, Bottom = 0 })
        if state.log then state.log("bússola do jogo %s: a do mod %s", on and "na tela" or "fora da tela", on and "desceu" or "voltou ao topo") end
    end
end

local function hideAll()
    if W and W.root.w:IsValid() then show(W.root, false) end
end

-- O que falta no mundo atual (só Lua). Refeito só quando a lista do mundo ou a versão do
-- tracker muda (tracker.version): entre mudanças, nenhuma pergunta por marcador.
local sel = { list = nil, ver = nil, open = {}, nOpen = 0, remaining = 0, blocked = 0 }
local function refreshOpen(list)
    local ver = state.version and state.version() or nil
    if ver and sel.list == list and sel.ver == ver then return end
    sel.list, sel.ver = list, ver
    local open, n, remaining, blocked = sel.open, 0, 0, 0
    for i = 1, #list do
        local m = list[i]
        if not state.isDone(m) then
            if state.isBlocked and state.isBlocked(m) then blocked = blocked + 1
            else
                remaining = remaining + 1
                if m.x then n = n + 1; open[n] = m end
            end
        end
    end
    for i = n + 1, sel.nOpen do open[i] = nil end
    sel.nOpen, sel.remaining, sel.blocked = n, remaining, blocked
end

-- Os mais perto, em vagas fixas (sem tabela nova nem sort por atualização).
local topM, topD = {}, {}
local function pickNearest(px, py, pz, want)
    local n, open = 0, sel.open
    for i = 1, sel.nOpen do
        local m = open[i]
        local dx, dy, dz = m.x - px, m.y - py, m.z - pz
        local d2 = dx * dx + dy * dy + dz * dz
        if n < want or d2 < topD[n] then
            local j = n < want and n + 1 or n
            while j > 1 and topD[j - 1] > d2 do
                topM[j], topD[j] = topM[j - 1], topD[j - 1]
                j = j - 1
            end
            topM[j], topD[j] = m, d2
            if n < want then n = n + 1 end
        end
    end
    for i = n + 1, 4 do topM[i], topD[i] = nil, nil end
end

-- A câmera lida da propriedade que GetCameraLocation/GetCameraRotation devolvem (o jogo a
-- preenche a cada frame): 18 µs as duas, contra 71 µs por função (devcmds/probe_rootloc.lua).
local function povOf(cm) return cm.CameraCachePrivate.POV end
local function k2Location(a) local l = a:K2_GetActorLocation(); return l.X, l.Y, l.Z end

-- Posição da personagem e da câmera: lidas a cada LOC_EVERY (a distância e a escolha dos mais
-- perto mudam devagar). A rotação da câmera, que move os pinos, a cada tick.
local LOC_EVERY = 0.1
local nextLoc = 0
local camX, camY = 0, 0

local function update()
    local list = state.enabled and state.currentMarkers() or nil
    if not list or #list == 0 then return hideAll() end
    -- Mundo trocando, carregando ou gravando: não mexe em nada.
    local p
    if state.readyPc then p = state.readyPc()
    elseif not state.worldReady or state.worldReady() then p = getPc() end
    if not p then return end
    local now = os.clock()
    if not findHud(p, now) then return end
    if not W then
        build(p)
        if state.onBuilt then state.onBuilt() end
    end

    local cm = p.PlayerCameraManager
    if cm and not cm:IsValid() then cm = nil end
    local pov
    if cm then
        local okP, v = pcall(povOf, cm)
        if okP then pov = v end
    end
    local pl = state.player
    if now >= nextLoc or not pl.x then
        nextLoc = now + LOC_EVERY
        local pawn = p.Pawn
        if not (pawn and pawn:IsValid()) then return hideAll() end
        local x, y, z = (state.location or k2Location)(pawn)
        pl.x, pl.y, pl.z, pl.at = x, y, z, now
        if pov then local c = pov.Location; camX, camY = c.X, c.Y
        elseif cm then local c = cm:GetCameraLocation(); camX, camY = c.X, c.Y
        else camX, camY = x, y end
        refreshOpen(list)
        pickNearest(x, y, z, math.min(4, state.maxShown or 4))
        if sel.remaining == 0 and sel.blocked == 0 then return hideAll() end
        -- Mesmas palavras da legenda do mapa; os indisponíveis só quando existem.
        -- Os formatos vêm de labels.lua no idioma do jogo; trocar o idioma também refaz o texto.
        local fmt, bfmt = state.text("remaining"), state.text("unavailable")
        if W.remaining ~= sel.remaining or W.remainingFmt ~= fmt then
            W.remaining, W.remainingFmt = sel.remaining, fmt
            setText(W.header, string.format(fmt, sel.remaining))
        end
        if W.blockedN ~= sel.blocked or W.blockedFmt ~= bfmt then
            W.blockedN, W.blockedFmt = sel.blocked, bfmt
            if sel.blocked > 0 then setText(W.blocked, string.format(bfmt, sel.blocked)) end
        end
        show(W.blocked, sel.blocked > 0)
        local m1 = topM[1]
        if m1 then
            if W.labelM ~= m1 or W.labelVer ~= sel.ver then
                W.labelM, W.labelVer = m1, sel.ver
                setText(W.label, clip(state.name(m1)))
            end
            local d = math.sqrt(topD[1])
            local key = distKey(d)
            local kfmt = state.text("km")
            if W.distKey ~= key or W.kmFmt ~= kfmt then W.distKey, W.kmFmt = key, kfmt; setText(W.dist, distText(key)) end
            setTextColor(W.dist, d < NEAR_M * 100 and AMBER or CYAN)
        end
        show(W.label, m1 ~= nil)
        show(W.dist, m1 ~= nil)
    elseif sel.remaining == 0 and sel.blocked == 0 then
        return hideAll()
    end
    show(W.root, true)
    avoidGameCompass(now)

    local yawDeg
    if pov then yawDeg = pov.Rotation.Yaw
    elseif cm then yawDeg = cm:GetCameraRotation().Yaw
    else yawDeg = p:GetControlRotation().Yaw end
    local yaw = math.rad(yawDeg)
    local half = W.half * K
    local edge
    for i = 1, 4 do
        local m = topM[i]
        local pin = W.pins[i]
        if m then
            local rel = math.atan(m.y - camY, m.x - camX) - yaw
            rel = (rel + math.pi) % (2 * math.pi) - math.pi
            local t = rel / (math.pi / 2) -- -1..1 dentro de ±90°; positivo = à direita
            if i == 1 then edge = t < -1 and "<" or (t > 1 and ">" or nil) end
            t = math.max(-1, math.min(1, t))
            setPos(pin, t * half, ROW_STRIP * K)
            setCat(pin, state.category and state.category(m) or "outfit")
            show(pin, true)
        else
            show(pin, false)
        end
    end
    show(W.left, edge == "<")
    show(W.right, edge == ">")
end

function M.remove()
    local root = _G.COLLECTIBLEPINS_UI_ROOT
    if root and root:IsValid() then pcall(function() root:RemoveFromParent() end) end
    _G.COLLECTIBLEPINS_UI_ROOT = nil
end

-- Quando atualizar. Mexer em widgets na hora errada derruba o jogo: o ExecuteInGameThread
-- desta versão do UE4SS roda dentro de qualquer função do jogo que esteja executando, às
-- vezes no meio do desenho da interface (crash ao abrir e fechar menus, dentro de
-- CanvasPanelSlot.SetPosition). Por isso a bússola só é atualizada dentro de um Tick de
-- Blueprint do próprio jogo: de preferência o da personagem, do controle ou da câmera (rodam
-- no tick do mundo, antes de a interface ser desenhada, e param com o jogo pausado nos
-- menus); senão o Tick do HUD (o mesmo momento em que o HUD mexe nos próprios widgets).
local TICK_INTERVAL = 0.033
local hookedAddr = {}
local hookFn, hookPath
local lastTick = 0
local warnedNoTick = false

local noPerf = { frame = function() end, run = function(_, fn, ...) return pcall(fn, ...) end }
local function onTick()
    local P = state.perf or noPerf
    P.frame("jogo") -- este Tick vem a cada frame: é onde perf.lua mede o tempo de frame
    local now = os.clock()
    if now - lastTick < TICK_INTERVAL then return end
    lastTick = now
    local job = state.pendingJob
    if job then
        state.pendingJob = nil
        local ok, err = P.run("job", job)
        if not ok and state.log then state.log("tarefa no tick falhou: %s", tostring(err)) end
    end
    local ok, err = P.run("compass", update)
    if not ok then
        errCount = errCount + 1
        if errCount <= 5 and state.log then state.log("bússola erro: %s", tostring(err)) end
    end
    -- Outras leituras que precisam do game thread (main.lua: a leitura ao vivo) vêm por aqui em
    -- vez de um ExecuteInGameThread por vez, que deixa memória presa no UE4SS.
    local gt = state.gameTick
    if gt then
        local okT, errT = pcall(gt, now)
        if not okT then
            errCount = errCount + 1
            if errCount <= 5 and state.log then state.log("tick do jogo: erro: %s", tostring(errT)) end
        end
    end
end

-- Procurar um caminho que não existe custa ~0,4 s de tela travada: cada caminho é tentado
-- uma vez só.
local triedPath = {}
local function bpFunction(obj, fname)
    if not (obj and obj:IsValid()) then return nil end
    local path = obj:GetClass():GetFullName():match("^%S+%s+(.+)$")
    if not (path and path:find("^/Game/")) then return nil end
    local fpath = path .. ":" .. fname
    if triedPath[fpath] == false then return nil end
    local f = StaticFindObject(fpath)
    if f and f:IsValid() then triedPath[fpath] = true; return fpath, f end
    triedPath[fpath] = false
    return nil
end

-- Chamado a cada segundo pelo laço principal: prende a atualização a um Tick seguro (uma vez,
-- e de novo se aquela classe sair da memória).
function M.attach(p)
    if hookFn and hookFn:IsValid() then return true end
    hookFn, hookPath = nil, nil
    -- O HUD só é procurado se os outros não servirem (main.lua chama isto já na entrada do
    -- mundo, quando o HUD pode ainda não existir).
    local cands = {
        { p.Pawn, "ReceiveTick" },
        { p, "ReceiveTick" },
        { p.PlayerCameraManager, "ReceiveTick" },
        { "hud", "Tick" },
    }
    for _, c in ipairs(cands) do
        local obj = c[1]
        if obj == "hud" then
            obj = nil
            pcall(function() if findHud(p, os.clock()) then obj = hudw end end)
        end
        local ok, fpath, f = pcall(bpFunction, obj, c[2])
        if ok and fpath then
            local addr = f:GetAddress()
            if not hookedAddr[addr] then
                RegisterHook(fpath, function() onTick() end)
                hookedAddr[addr] = true
            end
            hookFn, hookPath = f, fpath
            if state.log then state.log("bússola atualizada pelo tick de %s", fpath) end
            return true
        end
    end
    if not warnedNoTick and p.Pawn and p.Pawn:IsValid() and state.log then
        warnedNoTick = true
        state.log("nenhum tick seguro encontrado (personagem %s); bússola parada",
            p.Pawn:GetClass():GetFullName())
    end
    return false
end

function M.resetWorld()
    hudw, W, pc, hookFn, hookPath = nil, nil, nil, nil, nil
    nextFind, nextPc, nextHud, nextLoc = 0, 0, 0, 0
    sel.list, sel.ver = nil, nil
    for i = 1, 4 do topM[i], topD[i] = nil, nil end
    if state and state.player then state.player.x = nil end
    _G.COLLECTIBLEPINS_UI_ROOT = nil
end

function M.hasTick() return hookFn ~= nil and hookFn:IsValid() end

-- As duas fontes, procuradas já na entrada do mundo (main.lua): a primeira busca custa ~20 ms
-- cada, e na montagem da bússola ela caía com você já jogando.
function M.prefetchFonts()
    gameFont(FONT_MAIN)
    gameFont(FONT_SUB)
end

-- O mesmo na tela de carregamento, sem guardar o resultado: ali as fontes podem ainda não
-- existir, e uma falta guardada deixaria a bússola em Roboto até reiniciar o jogo.
function M.warmFonts()
    local n = 0
    for _, path in ipairs({ FONT_MAIN, FONT_SUB }) do
        local f = StaticFindObject(path)
        if f and f:IsValid() then n = n + 1 end
    end
    return n
end

function M.install(sharedState)
    state = sharedState
    -- Posição da personagem da última atualização (main.lua passa a live.due).
    state.player = state.player or { at = -math.huge }
    ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
    wll = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    uwClass = StaticFindObject("/Script/UMG.UserWidget")
end

return M
