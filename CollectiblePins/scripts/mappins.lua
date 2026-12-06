-- CollectiblePins mappins: marcadores no mapa do jogo (menu > Mapa) nos colecionáveis que faltam no
-- mundo atual: o ícone do próprio jogo para a categoria (icons.lua), na cor da categoria
-- (labels.lua), só o ícone, todos do mesmo tamanho visível (icons.scale). O nome aparece só no
-- ícone sob o ponteiro do mapa (pedido do usuário: texto demais na tela); com vários ícones no
-- mesmo lugar, os nomes de todos. Sem os ícones, losangos coloridos (caixas e baús menores).
-- Uma legenda no canto diz o que cada ícone é e quantos faltam nesta página do mapa.
--
-- Como o mapa do jogo funciona (WB_GameMenu_Map):
--   * cada área do mapa (MapAlias, ex. Xion_Ground) tem um volume no mundo (SBWorldMapVolume);
--     a imagem do mapa (ImageSize px, 2160) cobre o quadrado desse volume;
--   * um ponto do mundo vai para o mapa assim: x = s*(Y - centroY), y = -s*(X - centroX),
--     com s = ImageSize / (2 * meia-largura do volume) (no mapa, para cima é +X do mundo);
--   * os ícones do jogo ficam num Overlay (pai de Overlay_Active) com essa posição como
--     translação; arrastar e dar zoom move/escala o container inteiro (ScaleBox_Marker), e
--     cada ícone recebe escala 1/zoom para manter o tamanho na tela.
-- Os losangos entram nesse mesmo container, então acompanham arraste e zoom sozinhos.
--
-- Quando mexer: o jogo pausa nos menus (o Tick da personagem para), então a atualização roda
-- dentro do Tick do próprio widget do mapa, o mesmo momento em que ele mexe nos seus ícones.
local M = {}

local MAP_TICK = "/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C:Tick"
local PINK = { R = 1.0, G = 0.45, B = 0.78, A = 1.0 }
-- Paleta da revisão de UI (docs/UI-REVIEW.md), a mesma da bússola. Cores lineares do UMG.
local INK = { R = 0.888, G = 0.921, B = 0.956, A = 1.0 }
local DIM = { R = 0.397, G = 0.503, B = 0.584, A = 1.0 }
local CYAN = { R = 0.078, G = 0.578, B = 0.791, A = 1.0 }
local CYAN_LINE = { R = 0.078, G = 0.578, B = 0.791, A = 0.55 }
local SHADOW = { R = 0.0, G = 0.0, B = 0.0, A = 0.9 }
local TOOLTIP = { R = 0.01, G = 0.015, B = 0.03, A = 0.85 } -- fundo da dica, como a do jogo
-- Fontes do jogo (compostas; o latim delas é Rajdhani, a fonte dos menus). Sem elas, Roboto.
local FONT_MAIN, FONT_SUB = "/Game/Art/Font/Bold.Bold", "/Game/Art/Font/Mideum.Mideum"
local PIN_SIZE = 36   -- losango (sem os ícones do jogo)
local ICON_SIZE = 54  -- tamanho-base do ícone; o desenho ocupa icons.VISIBLE dele
local LABEL_SIZE = 26
local FULL_UPDATE = 0.2 -- s entre recálculos da lista (o mapa é estático)
-- Hover: o ponteiro conta como em cima do ícone até HOVER_SLACK vezes a metade do desenho.
local HOVER_SLACK = 1.25
local HOVER_MAX_NAMES = 4
-- Caixas e baús: losango menor (sem os ícones do jogo).
local SMALL = { box = 0.65, chest = 0.8 }
local LEGEND_ICON = 30
-- Legenda: na tela do mapa (unidades de 4K), abaixo do bloco do nome da área (o nome grande,
-- o nome em português e o código de barras), alinhada às bordas dele: x de 313 a 752.
local LEGEND_L, LEGEND_R, LEGEND_Y, LEGEND_ROW = 313, 752, 530, 36
-- Ordem da legenda (a mesma prioridade do gerador do banco).
local CAT_ORDER = { "outfit", "exospine", "weaponcore", "bodycore", "betacore", "dronecore", "tumblercore",
    "gear", "passcode", "can", "document", "memory", "photo", "chest", "box" }

local state
local hooked = false
local wbl, uwClass, GS, volClass
local c -- widgets criados no widget do mapa atual
local vols = {} -- [worldPath .. alias] = { ox, oy, oz, ex, ey, ez } ou false
-- Tabelas de saída das buscas de atores e widgets, reaproveitadas: o UE4SS v3.0.1 guarda para
-- sempre a tabela de saída de cada chamada, com o que ele pôs nela (veja live.lua).
local volsOut, topOut = {}, {}
local function emptied(t) for i = #t, 1, -1 do t[i] = nil end return t end
local lastFull = 0
local uid = 0
local errCount = 0

-- Função fixa para o pcall: este Tick vem a cada frame, e uma closure nova por chamada é lixo.
local function getObj(v) return v:get() end
local function unwrap(v)
    local ok, r = pcall(getObj, v)
    if ok and r then return r end
    return v
end

local function log(...) if state and state.log then state.log(...) end end

-- Ícones do jogo disponíveis (icons.lua)? Só dentro do Tick do mapa.
local function iconsOn() return state.icons ~= nil and state.icons.ready() end

local function construct(path, outer, name)
    uid = uid + 1
    return StaticConstructObject(StaticFindObject(path), outer, FName(string.format("CollectiblePins_Map%s_%d_%d", name, os.time() % 100000, uid)))
end

-- Fontes do jogo, procuradas uma vez (o caminho existe: são as do menu).
local fonts = {}
local function useFont(tb, path)
    if fonts[path] == nil then
        local f = StaticFindObject(path)
        fonts[path] = (f and f:IsValid()) and f or false
    end
    if fonts[path] then
        tb.Font.FontObject = fonts[path]
        tb.Font.TypefaceFontName = FName("Default")
    end
end

-- O container dos ícones do jogo (pai de Overlay_Active). Pode não existir ainda (ou já ter
-- saído) quando o Tick do mapa roda durante a abertura/fechamento do menu: aí não montamos
-- nada neste tick (antes isso dava "UObject instance is nullptr" em AddChildToOverlay).
local function iconHost(map)
    local ok, host = pcall(function()
        local a = map.Overlay_Active
        if not (a and a:IsValid()) then return nil end
        return a:GetParent()
    end)
    if ok and host and host:IsValid() then return host end
    return nil
end

-- Tira widgets do mod que sobraram num painel (de uma versão anterior carregada a quente, por
-- exemplo). Do fim para o começo, pelo nome.
local function removeStale(panel, prefix)
    local n = 0
    pcall(function()
        for i = panel:GetChildrenCount() - 1, 0, -1 do
            local ch = panel:GetChildAt(i)
            if ch and ch:IsValid() and ch:GetFName():ToString():sub(1, #prefix) == prefix then
                panel:RemoveChildAt(i)
                n = n + 1
            end
        end
    end)
    if n > 0 then log("pins do mapa: %d widgets antigos removidos", n) end
end

local function textBlock(tree, name, size, color, font)
    local tb = construct("/Script/UMG.TextBlock", tree, name)
    useFont(tb, font)
    tb.Font.Size = size
    tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    tb:SetVisibility(1)
    return tb
end

local function shadowed(tb)
    tb:SetShadowOffset({ X = 2, Y = 2 })
    tb:SetShadowColorAndOpacity(SHADOW)
    return tb
end

-- Um filete: Image sem textura (quadrado pintado), do tamanho pedido.
local function hairline(tree, name, color)
    local im = construct("/Script/UMG.Image", tree, name)
    im:SetColorAndOpacity(color)
    im:SetVisibility(1)
    if not pcall(function() im:SetBrushSize({ X = 1, Y = 1 }) end) then
        pcall(function() im.Brush.ImageSize = { X = 1, Y = 1 } end)
    end
    return im
end

-- Dica do ponteiro como a do próprio jogo (o "Xion / Caminho" do marcador): fundo azul-escuro
-- quase opaco, por item o nome e, embaixo, a categoria em cinza; itens separados por um filete.
-- Se o Border não puder ser criado, volta ao texto solto com sombra (como antes).
local function buildTip(tree, lov)
    local ok, tip = pcall(function()
        local b = construct("/Script/UMG.Border", tree, "Tip")
        b:SetBrushColor(TOOLTIP)
        b:SetPadding({ Left = 14, Top = 10, Right = 14, Bottom = 10 })
        b:SetVisibility(1)
        local box = construct("/Script/UMG.VerticalBox", tree, "TipBox")
        box:SetVisibility(3)
        b:SetContent(box)
        local rows = {}
        for i = 1, HOVER_MAX_NAMES do
            local r = {}
            if i > 1 then
                r.line = { w = hairline(tree, "TipLine", CYAN_LINE), shown = false }
                local ls = box:AddChildToVerticalBox(r.line.w)
                ls:SetHorizontalAlignment(0) -- largura toda
                ls:SetPadding({ Left = 0, Top = 8, Right = 0, Bottom = 8 })
            end
            r.name = { w = textBlock(tree, "TipName", LABEL_SIZE, INK, FONT_MAIN), shown = false }
            box:AddChildToVerticalBox(r.name.w)
            r.word = { w = textBlock(tree, "TipWord", 20, DIM, FONT_SUB), shown = false }
            box:AddChildToVerticalBox(r.word.w)
            rows[i] = r
        end
        local more = { w = textBlock(tree, "TipMore", 20, DIM, FONT_SUB), shown = false }
        local ms = box:AddChildToVerticalBox(more.w)
        ms:SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 0 })
        return { w = b, rows = rows, more = more, shown = false }
    end)
    local lb
    if ok and tip then
        lb = tip
    else
        log("pins do mapa: dica com fundo indisponível (%s), texto solto", tostring(tip))
        lb = { w = shadowed(textBlock(tree, "Label", LABEL_SIZE, INK, FONT_MAIN)), shown = false }
    end
    local s2 = lov:AddChildToOverlay(lb.w)
    s2:SetHorizontalAlignment(1) -- esquerda
    s2:SetVerticalAlignment(2)
    lb.w:SetRenderTransformPivot({ X = 0, Y = 0.5 }) -- a escala de zoom encolhe a partir da esquerda
    return lb
end

local function build(map, host)
    removeStale(host, "CollectiblePins_Map")
    local ov = construct("/Script/UMG.Overlay", map.WidgetTree, "Root")
    ov:SetVisibility(3)
    local slot = host:AddChildToOverlay(ov)
    slot:SetHorizontalAlignment(0)
    slot:SetVerticalAlignment(0)
    -- O nome fica num Overlay próprio, adicionado depois, para ficar por cima de todos os ícones.
    local lov = construct("/Script/UMG.Overlay", map.WidgetTree, "Labels")
    lov:SetVisibility(3)
    local ls = host:AddChildToOverlay(lov)
    ls:SetHorizontalAlignment(0)
    ls:SetVerticalAlignment(0)
    local label = buildTip(map.WidgetTree, lov)
    -- O container tem o tamanho da imagem Image_ForSizeDummy; o centro dele é a origem das
    -- posições. O nome fica alinhado à esquerda (a largura do texto não é conhecida), então
    -- precisa da metade da largura do container.
    local halfW = 1820
    pcall(function()
        local width = map.Image_ForSizeDummy.Brush.ImageSize.X
        if width and width > 0 then halfW = width / 2 end
    end)
    c = { map = map, addr = map:GetAddress(), ov = ov, pins = {}, alias = nil, halfW = halfW, legend = nil,
        label = label }
end

-- Legenda (docs/UI-REVIEW.md P1-7): uma coluna com as bordas do bloco do nome da área, presa à
-- raiz do widget do mapa (fixa na tela, fora do container que arrasta e dá zoom). Cabeçalho
-- "FALTAM AQUI" em ciano com o total à direita, os indisponíveis embaixo (só se houver), um
-- filete, e uma linha por categoria presente: ícone, nome, quantidade alinhada à direita. Sem
-- painel de fundo: o lado esquerdo do menu já é escuro, e o jogo põe os títulos direto nele.
-- Só se a raiz for um CanvasPanel; senão, sem legenda (nada de adivinhar outro tipo de painel).
local function buildLegend()
    c.legend = false
    local root = nil
    pcall(function() root = c.map.WidgetTree.RootWidget end)
    if not (root and root:IsValid()) then return end
    local cls = ""
    pcall(function() cls = root:GetClass():GetFName():ToString() end)
    if cls ~= "CanvasPanel" then log("pins do mapa: raiz do mapa é %s, legenda desligada", cls); return end
    removeStale(root, "CollectiblePins_MapLegend")
    local tree = c.map.WidgetTree
    -- alignX: 0 = o ponto é a borda esquerda, 1 = a direita. O y é sempre o centro.
    local function onCanvas(w, alignX, size)
        local s = root:AddChildToCanvas(w)
        s:SetAutoSize(size == nil)
        if size then s:SetSize(size) end
        s:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
        s:SetAlignment({ X = alignX, Y = 0.5 })
        s:SetZOrder(1000)
        return { w = w, slot = s, shown = false }
    end
    local function text(size, color, font, alignX)
        return onCanvas(shadowed(textBlock(tree, "LegendText", size, color, font)), alignX)
    end
    local lg = { rows = {} }
    lg.title = text(22, CYAN, FONT_MAIN, 0)
    pcall(function() lg.title.w.Font.LetterSpacing = 80 end)
    lg.title.slot:SetPosition({ X = LEGEND_L, Y = LEGEND_Y })
    lg.title.text = state.text("legend")
    lg.title.w:SetText(state.ktl:Conv_StringToText(lg.title.text))
    lg.total = text(30, INK, FONT_MAIN, 1)
    lg.total.slot:SetPosition({ X = LEGEND_R, Y = LEGEND_Y })
    lg.blocked = text(18, DIM, FONT_SUB, 0)
    lg.blocked.slot:SetPosition({ X = LEGEND_L, Y = LEGEND_Y + 30 })
    lg.line = onCanvas(hairline(tree, "LegendLine", CYAN_LINE), 0, { X = LEGEND_R - LEGEND_L, Y = 2 })
    for i = 1, #CAT_ORDER do
        local im = construct("/Script/UMG.Image", tree, "LegendPin")
        im:SetColorAndOpacity(PINK)
        im:SetVisibility(1)
        local pin
        if iconsOn() then
            pin = onCanvas(im, 0.5, { X = LEGEND_ICON, Y = LEGEND_ICON }) -- ícone do jogo (pintado e escalado em updateLegend)
        else
            pin = onCanvas(im, 0.5, { X = 16, Y = 16 })
            im:SetRenderTransformAngle(45)
        end
        lg.rows[i] = { pin = pin, text = text(22, INK, FONT_SUB, 0), count = text(22, INK, FONT_MAIN, 1) }
    end
    c.legend = lg
end

-- Posições que dependem de haver a linha dos indisponíveis (o filete e as linhas descem).
local function layoutLegend(lg, withBlocked)
    if lg.withBlocked == withBlocked then return end
    lg.withBlocked = withBlocked
    local lineY = (withBlocked and LEGEND_Y + 30 or LEGEND_Y) + 26
    lg.line.slot:SetPosition({ X = LEGEND_L, Y = lineY })
    for i, r in ipairs(lg.rows) do
        local y = lineY + 30 + (i - 1) * LEGEND_ROW
        r.pin.slot:SetPosition({ X = LEGEND_L + 16, Y = y })
        r.text.slot:SetPosition({ X = LEGEND_L + 44, Y = y })
        r.count.slot:SetPosition({ X = LEGEND_R, Y = y })
    end
end

local function vis(e, on)
    if e.shown ~= on then e.shown = on; e.w:SetVisibility(on and 3 or 1) end
end

local function setText(e, s)
    if e.text ~= s then e.text = s; e.w:SetText(state.ktl:Conv_StringToText(s)) end
end

local function hideRow(r) vis(r.pin, false); vis(r.text, false); vis(r.count, false) end

-- counts[cat] = quantos faltam nesta página; blocked = indisponíveis nesta página.
local function updateLegend(counts, total, blocked)
    if c.legend == nil then buildLegend() end
    local lg = c.legend
    if not lg then return end
    local on = total > 0 or blocked > 0
    vis(lg.title, on); vis(lg.total, on); vis(lg.line, on)
    if not on then
        vis(lg.blocked, false)
        for _, r in ipairs(lg.rows) do hideRow(r) end
        return
    end
    setText(lg.title, state.text("legend")) -- o idioma pode ter mudado desde a montagem
    setText(lg.total, tostring(total))
    layoutLegend(lg, blocked > 0)
    if blocked > 0 then setText(lg.blocked, string.format(state.text("unavailable"), blocked)) end
    vis(lg.blocked, blocked > 0)
    local i = 0
    for _, cat in ipairs(CAT_ORDER) do
        local n = counts[cat]
        if n and n > 0 then
            i = i + 1
            local r = lg.rows[i]
            if r.pin.cat ~= cat then
                r.pin.cat = cat
                local col = state.color(cat)
                local tex = iconsOn() and state.icons.texture(cat)
                if tex then
                    r.pin.w:SetBrushFromTexture(tex, false)
                    r.pin.w:SetColorAndOpacity(state.icons.tint(cat, col))
                    local sz = LEGEND_ICON * state.icons.scale(cat)
                    r.pin.slot:SetSize({ X = sz, Y = sz })
                else
                    r.pin.w:SetColorAndOpacity({ R = col[1], G = col[2], B = col[3], A = 1.0 })
                end
            end
            setText(r.text, state.word(cat))
            setText(r.count, tostring(n))
            vis(r.pin, true); vis(r.text, true); vis(r.count, true)
        end
    end
    for j = i + 1, #lg.rows do hideRow(lg.rows[j]) end
end

local function centered(im, size)
    pcall(function() im:SetBrushSize({ X = size, Y = size }) end)
    im:SetVisibility(3)
    local s = c.ov:AddChildToOverlay(im)
    s:SetHorizontalAlignment(2)
    s:SetVerticalAlignment(2)
end

-- Pino: o ícone do jogo, ou um losango colorido sem os ícones.
local function newPin()
    local tree = c.map.WidgetTree
    local iconic = iconsOn()
    local im = construct("/Script/UMG.Image", tree, "Pin")
    im:SetColorAndOpacity(PINK)
    centered(im, iconic and ICON_SIZE or PIN_SIZE)
    if not iconic then im:SetRenderTransformAngle(45) end
    local pin = { im = im, iconic = iconic, shown = true }
    c.pins[#c.pins + 1] = pin
    return pin
end

local function show(pin, on)
    if pin.shown ~= on then
        pin.shown = on
        pin.im:SetVisibility(on and 3 or 1)
    end
end

-- Volume do mapa para esta área no mundo atual (barato: só os atores daquela classe).
local function volumeFor(alias)
    local key = tostring(state.worldPath and state.worldPath() or "") .. "|" .. alias
    if vols[key] ~= nil then return vols[key] end
    vols[key] = false
    local acts = emptied(volsOut)
    GS:GetAllActorsOfClass(state.getPc(), volClass, acts)
    for _, v in ipairs(acts) do
        local a = unwrap(v)
        if a and a:IsValid() and a.MapAlias:ToString() == alias then
            local o, e = {}, {}
            a:GetActorBounds(false, o, e, false)
            if e.X and e.X > 0 then
                vols[key] = { ox = o.X, oy = o.Y, oz = o.Z, ex = e.X, ey = e.Y, ez = e.Z }
            end
        end
    end
    return vols[key]
end

local ZMARGIN = 4000

-- Escala do mapa (1 / CurrentSize). Durante a animação do zoom (~1-2 s) ela muda a cada frame, e
-- cada pino recebe 1/zoom para manter o tamanho na tela: reescalar os ~150 pinos por frame
-- custava 12-14 ms por frame, e o jogo caía de 144 para ~120 fps enquanto o zoom animava
-- (rodada C3, 2026-12-06). Agora: mudanças abaixo de 0,3% não se veem e não são reaplicadas, e
-- no máximo SCALE_BATCH pinos são reescalados por frame, em rodízio (cada um a cada ~4 frames).
local K_EPS = 0.003
local SCALE_BATCH = 40
local function kChanged(a, b) return not a or math.abs(a - b) > b * K_EPS end

local function place(pin, tx, ty, k, text, cat)
    pin.name = text
    local catChanged = pin.cat ~= cat
    if catChanged then
        pin.cat = cat
        local col = state.color and state.color(cat)
        local tex = pin.iconic and state.icons.texture(cat)
        if tex then
            pin.im:SetBrushFromTexture(tex, false)
            pin.im:SetColorAndOpacity(state.icons.tint(cat, col or { 1, 0.45, 0.78 }))
        else
            pin.im:SetColorAndOpacity(col and { R = col[1], G = col[2], B = col[3], A = 1.0 } or PINK)
        end
    end
    if pin.tx ~= tx or pin.ty ~= ty then
        pin.tx, pin.ty = tx, ty
        pin.im:SetRenderTranslation({ X = tx, Y = ty })
    end
    if catChanged or kChanged(pin.k, k) then
        pin.k = k
        local f = pin.iconic and state.icons.scale(cat) or SMALL[cat] or 1
        pin.im:SetRenderScale({ X = k * f, Y = k * f })
    end
end

-- Metade do desenho antes da escala inversa aplicada a cada pino.
local function halfDrawing(pin)
    if pin.iconic then return ICON_SIZE * state.icons.VISIBLE * 0.5 end
    return PIN_SIZE * 0.7 * (SMALL[pin.cat] or 1)
end

-- As duas linhas de um item na dica: o nome e, embaixo, a categoria, como o "Xion / Caminho" do
-- jogo. Sem repetir: "Pen drive: Memória de Luke" vira "Memória de Luke" / "Pen drive", e "Baú"
-- (nome igual à categoria) fica numa linha só.
local function tipLines(name, cat)
    local word = state.word and state.word(cat) or ""
    if word == "" or name == word then return name, nil end
    local prefix = word .. ": "
    if name:sub(1, #prefix) == prefix then return name:sub(#prefix + 1), word end
    return name, word
end

-- PointerPosition e os pinos têm a mesma origem: o centro de Overlay_70. O ponteiro, como
-- os pinos, já herda o arraste e o zoom de ScaleBox_Marker. Só o raio de detecção encolhe
-- em coordenadas locais com o zoom, junto com o desenho do pino.
-- Sem lixo por frame: os pinos sob o ponteiro vão para vagas fixas (os HOVER_MAX_NAMES mais
-- perto, por inserção), e a dica só é refeita quando o conjunto muda, comparado pino a pino.
local hitPin, hitD2 = {}, {}
local lastPin, lastName, lastN, lastTotal = {}, {}, 0, -1
local function pointer(map) local v = map.PointerPosition; return v.X, v.Y end

local function hover(map, k)
    local lb = c.label
    local ok, px, py = pcall(pointer, map)
    local n, total = 0, 0
    if ok and px then
        for _, pin in ipairs(c.pins) do
            if pin.shown and pin.tx then
                local dx, dy = pin.tx - px, pin.ty - py
                local r = halfDrawing(pin) * k * HOVER_SLACK
                local d2 = dx * dx + dy * dy
                if d2 <= r * r then
                    total = total + 1
                    if n < HOVER_MAX_NAMES or d2 < hitD2[n] then
                        local j = n < HOVER_MAX_NAMES and n + 1 or n
                        while j > 1 and hitD2[j - 1] > d2 do
                            hitPin[j], hitD2[j] = hitPin[j - 1], hitD2[j - 1]
                            j = j - 1
                        end
                        hitPin[j], hitD2[j] = pin, d2
                        if n < HOVER_MAX_NAMES then n = n + 1 end
                    end
                end
            end
        end
    end
    if total == 0 then
        if lb.shown then lb.shown = false; lb.w:SetVisibility(1) end
        return
    end
    local best = hitPin[1]
    local same = lastTotal == total and lastN == n
    if same then
        for i = 1, n do
            if lastPin[i] ~= hitPin[i] or lastName[i] ~= hitPin[i].name then same = false; break end
        end
    end
    if not same then
        lastTotal, lastN = total, n
        for i = 1, n do lastPin[i], lastName[i] = hitPin[i], hitPin[i].name end
        if lb.rows then
            for i, r in ipairs(lb.rows) do
                local on = i <= n
                local word
                if on then
                    local name
                    name, word = tipLines(hitPin[i].name or "?", hitPin[i].cat)
                    setText(r.name, name)
                    if word then setText(r.word, word) end
                end
                vis(r.name, on); vis(r.word, on and word ~= nil)
                if r.line then vis(r.line, on) end
            end
            if total > n then setText(lb.more, string.format("(+%d)", total - n)) end
            vis(lb.more, total > n)
        else
            local names = {}
            for i = 1, n do names[i] = hitPin[i].name or "?" end
            if total > n then names[#names + 1] = string.format("(+%d)", total - n) end
            lb.w:SetText(state.ktl:Conv_StringToText(table.concat(names, "\n")))
        end
    end
    local x = c.halfW + best.tx + (halfDrawing(best) + 8) * k
    if math.abs((lb.x or math.huge) - x) > 0.5 or lb.y ~= best.ty then
        lb.x, lb.y = x, best.ty
        lb.w:SetRenderTranslation({ X = x, Y = best.ty })
    end
    if kChanged(lb.k, k) then
        lb.k = k
        lb.w:SetRenderScale({ X = k, Y = k })
    end
    if not lb.shown then lb.shown = true; lb.w:SetVisibility(3) end
end

-- Pinos da página atual do mapa. Refeitos só quando a página, a lista do mundo ou a versão do
-- tracker mudam (o mapa é estático; com o menu aberto, só o save no disco muda o tracker).
local EMPTY = {}
-- Criar um pino (Image + slot no overlay) custa ~0,45 ms: os ~150 da primeira abertura davam um
-- frame de 68-94 ms (rodada C5). Agora no máximo NEW_PER_FRAME por frame; a lista é refeita no
-- frame seguinte até todos existirem (~13 frames, ~0,1 s). A legenda já sai com o total certo.
local NEW_PER_FRAME = 12
local function placeAll(map, k)
    local list = (state.enabled and state.currentMarkers()) or EMPTY
    local alias = map.MapAlias:ToString()
    local ver = state.version and state.version() or nil
    if ver and c.selVer == ver and c.selAlias == alias and c.selList == list then return false end
    c.selVer, c.selAlias, c.selList = ver, alias, list
    local vol = volumeFor(alias)
    local n, blocked, budget, more = 0, 0, NEW_PER_FRAME, false
    local counts = {}
    if vol then
        local s = map.ImageSize / (2 * vol.ex)
        for _, m in ipairs(list) do
            if m.x and m.z and math.abs(m.x - vol.ox) <= vol.ex and math.abs(m.y - vol.oy) <= vol.ey
                and math.abs(m.z - vol.oz) <= vol.ez + ZMARGIN and not state.isDone(m) then
                if state.isBlocked(m) then
                    blocked = blocked + 1
                else
                    n = n + 1
                    local cat = state.category and state.category(m) or "outfit"
                    counts[cat] = (counts[cat] or 0) + 1
                    local pin = c.pins[n]
                    if not pin and budget > 0 then budget = budget - 1; pin = newPin() end
                    if pin then
                        place(pin, s * (m.y - vol.oy), -s * (m.x - vol.ox), k, state.name(m), cat)
                        show(pin, true)
                    else
                        more = true
                    end
                end
            end
        end
    end
    for i = n + 1, #c.pins do show(c.pins[i], false) end
    if state.color and state.word then updateLegend(counts, n, blocked) end
    if more then c.selVer = nil end -- faltam pinos: refaz no próximo frame
    return true, more
end

-- O ponteiro é lido a no máximo 60 Hz (o nome sob ele mudar 16 ms depois não se vê), e sempre
-- que o zoom muda (a dica acompanha a escala).
local HOVER_EVERY = 1 / 60
local nextHover, hoverK = 0, nil

local recentBuilds, broken = {}, false
local function update(map)
    if broken or not (map and map:IsValid()) then return end
    -- Cada leitura de um objeto do jogo vira um objeto Lua novo, então "==" entre eles dá
    -- sempre falso: compare pelo endereço.
    if not (c and c.addr == map:GetAddress() and c.ov:IsValid()) then
        if state.worldReady and not state.worldReady() then return end
        local host = iconHost(map)
        if not host then return end -- mapa abrindo/fechando: tenta no próximo tick
        -- Trava de segurança: recriar várias vezes seguidas é bug; para em vez de empilhar widgets.
        local now = os.clock()
        table.insert(recentBuilds, now)
        if #recentBuilds > 5 then table.remove(recentBuilds, 1) end
        if #recentBuilds == 5 and now - recentBuilds[1] < 10 then
            broken = true
            log("pins do mapa: recriados demais, desligados até reiniciar o jogo")
            return
        end
        local t0 = os.clock()
        build(map, host)
        if state.perf then state.perf.mark("mapa:montar", os.clock() - t0) end
        nextHover, hoverK = 0, nil
    end
    local size = map.CurrentSize
    local k = (size and size > 0) and 1 / size or 1
    local now = os.clock()
    local placed = false
    if now - lastFull >= FULL_UPDATE then
        lastFull = now
        -- A conferência completa do mundo (viewport, mundo, endereço) vem aqui, 5 vezes por
        -- segundo; a cada frame, só as travas do Lua (tickBody).
        if state.worldReady and not state.worldReady() then return end
        local t0 = os.clock()
        local more
        placed, more = placeAll(map, k)
        if more then lastFull = -math.huge end
        if placed and state.perf then state.perf.mark("mapa:pinos", os.clock() - t0) end
    end
    -- Só a escala muda entre recálculos (animação de zoom): reescala em rodízio, SCALE_BATCH
    -- pinos por frame, até uma volta inteira não achar nenhum fora da escala atual.
    if placed then
        c.lastK, c.sweep = k, nil
    elseif kChanged(c.lastK, k) then
        c.lastK = k
        c.sweep = c.sweep or 1
    end
    if c.sweep then
        local pins = c.pins
        local total, i, done, checked = #pins, c.sweep, 0, 0
        if i > total then i = 1 end
        while checked < total and done < SCALE_BATCH do
            local pin = pins[i]
            if pin.shown and pin.tx and kChanged(pin.k, k) then
                place(pin, pin.tx, pin.ty, k, pin.name, pin.cat)
                done = done + 1
            end
            checked = checked + 1
            i = i % total + 1
        end
        c.sweep = done > 0 and i or nil
    end
    if placed or kChanged(hoverK, k) or now >= nextHover then
        nextHover, hoverK = now + HOVER_EVERY, k
        hover(map, k)
    end
end

-- Se o Tick do mapa acabar com dois ganchos (registrado de novo depois de uma troca de mapa,
-- num UE4SS que guarda o gancho pelo nome), a segunda chamada do mesmo quadro não faz nada.
local lastTickAt = -math.huge
local function tickBody(ctx) -- criada uma vez: uma closure nova por frame era lixo à toa
    if state.flagsReady then
        if state.flagsReady() then update(unwrap(ctx)) end
    elseif not state.worldReady or state.worldReady() then
        update(unwrap(ctx))
    end
end
local function onTick(ctx)
    local now = os.clock()
    if now - lastTickAt < 0.002 then return end
    lastTickAt = now
    local P = state.perf
    if P then P.frame("mapa") end -- com o menu aberto, o tempo de frame vem deste Tick
    local ok, err
    if P then ok, err = P.run("map", tickBody, ctx) else ok, err = pcall(tickBody, ctx) end
    if not ok then
        errCount = errCount + 1
        if errCount <= 5 then log("pins do mapa: erro: %s", tostring(err)) end
    end
end

-- Chamado a cada segundo pelo laço principal. O gancho no Tick do mapa é conferido na
-- primeira vez que o menu do jogo está aberto em cada mundo (aí a classe do mapa certamente já
-- carregou; procurar um caminho que ainda não existe custa ~0,4 s, então nunca tentamos às
-- cegas). A troca de mapa pode coletar e recarregar a classe do mapa em outro endereço, e o
-- gancho antigo pode não valer para a função nova: aí ele é registrado de novo.
function M.attach(p)
    if hooked then return end
    local top = emptied(topOut)
    wbl:GetAllWidgetsOfClass(p, top, uwClass, true)
    local menuOpen = false
    for _, v in ipairs(top) do
        local w = unwrap(v)
        if w and w:IsValid() and w:GetClass():GetFName():ToString() == "WB_GameMenu_Master_C" then menuOpen = true; break end
    end
    if not menuOpen then return end
    hooked = true
    local fn = StaticFindObject(MAP_TICK)
    if not (fn and fn:IsValid()) then log("pins do mapa: Tick do mapa não encontrado") return end
    local addr = fn:GetAddress()
    local prev = _G.COLLECTIBLEPINS_MAP_HOOKED -- endereço da função com gancho (true: cópia antiga, sem endereço)
    if prev == addr or prev == true then _G.COLLECTIBLEPINS_MAP_HOOKED = addr; return end
    -- O gancho chama a versão instalada mais recente (troca a quente pelo canal de dev).
    RegisterHook(MAP_TICK, function(ctx) local f = _G.COLLECTIBLEPINS_MAP_TICK; if f then f(ctx) end end)
    _G.COLLECTIBLEPINS_MAP_HOOKED = addr
    if prev then log("pins do mapa: o Tick do mapa mudou de endereço com a troca; gancho registrado de novo")
    else log("pins do mapa: ligados") end
end

function M.resetWorld()
    hooked = false
    c, lastFull, vols = nil, 0, {}
end

function M.install(sharedState)
    state = sharedState
    _G.COLLECTIBLEPINS_MAP_TICK = onTick
    wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    uwClass = StaticFindObject("/Script/UMG.UserWidget")
    GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    volClass = StaticFindObject("/Script/SB.SBWorldMapVolume")
end

return M
