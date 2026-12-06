-- OutfitPins mappins: marcadores no mapa do jogo (menu > Mapa) nos colecionáveis que faltam no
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
local WHITE = { R = 1.0, G = 1.0, B = 1.0, A = 0.95 }
local DIM = { R = 0.85, G = 0.85, B = 0.9, A = 0.9 }
local PIN_SIZE = 36   -- losango (sem os ícones do jogo)
local ICON_SIZE = 54  -- tamanho-base do ícone; o desenho ocupa icons.VISIBLE dele
local LABEL_SIZE = 26
local FULL_UPDATE = 0.2 -- s entre recálculos da lista (o mapa é estático)
-- Hover: o ponteiro conta como em cima do ícone até HOVER_SLACK vezes a metade do desenho.
local HOVER_SLACK = 1.25
local HOVER_MAX_NAMES = 4
-- Caixas e baús: losango menor (sem os ícones do jogo).
local SMALL = { box = 0.65, chest = 0.8 }
local LEGEND_ICON = 36
-- Legenda: na tela do mapa (unidades de 4K), canto superior esquerdo, abaixo das abas do menu.
local LEGEND_X, LEGEND_Y, LEGEND_ROW, LEGEND_TEXT = 110, 530, 40, 24 -- abaixo do nome da área (XION) e da linha decorativa
-- Ordem da legenda (a mesma prioridade do gerador do banco).
local CAT_ORDER = { "outfit", "exospine", "weaponcore", "bodycore", "betacore", "dronecore", "tumblercore",
    "gear", "passcode", "can", "document", "memory", "chest", "box" }

local state
local hooked = false
local wbl, uwClass, GS, volClass
local c -- widgets criados no widget do mapa atual
local vols = {} -- [worldPath .. alias] = { ox, oy, oz, ex, ey, ez } ou false
local lastFull = 0
local uid = 0
local errCount = 0

local function unwrap(v)
    local ok, r = pcall(function() return v:get() end)
    if ok and r then return r end
    return v
end

local function log(...) if state and state.log then state.log(...) end end

-- Ícones do jogo disponíveis (icons.lua)? Só dentro do Tick do mapa.
local function iconsOn() return state.icons ~= nil and state.icons.ready() end

local function construct(path, outer, name)
    uid = uid + 1
    return StaticConstructObject(StaticFindObject(path), outer, FName(string.format("OutfitPins_Map%s_%d_%d", name, os.time() % 100000, uid)))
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

local function build(map, host)
    removeStale(host, "OutfitPins_Map")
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
    local tb = construct("/Script/UMG.TextBlock", map.WidgetTree, "Label")
    tb.Font.Size = LABEL_SIZE
    tb:SetColorAndOpacity({ SpecifiedColor = WHITE, ColorUseRule = 0 })
    tb:SetShadowOffset({ X = 2, Y = 2 })
    tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.9 })
    tb:SetVisibility(1)
    local s2 = lov:AddChildToOverlay(tb)
    s2:SetHorizontalAlignment(1) -- esquerda
    s2:SetVerticalAlignment(2)
    tb:SetRenderTransformPivot({ X = 0, Y = 0.5 }) -- a escala de zoom encolhe a partir da esquerda
    -- O container tem o tamanho da imagem Image_ForSizeDummy; o centro dele é a origem das
    -- posições. O nome fica alinhado à esquerda (a largura do texto não é conhecida), então
    -- precisa da metade da largura do container.
    local halfW = 1820
    pcall(function()
        local width = map.Image_ForSizeDummy.Brush.ImageSize.X
        if width and width > 0 then halfW = width / 2 end
    end)
    c = { map = map, addr = map:GetAddress(), ov = ov, pins = {}, alias = nil, halfW = halfW, legend = nil,
        label = { w = tb, shown = false } }
end

-- Legenda: um texto de título e uma linha (losango + texto) por categoria presente, presos à
-- raiz do widget do mapa (fixos na tela, fora do container que arrasta e dá zoom). Só se a
-- raiz for um CanvasPanel; senão, sem legenda (nada de adivinhar outro tipo de painel).
local function buildLegend()
    c.legend = false
    local root = nil
    pcall(function() root = c.map.WidgetTree.RootWidget end)
    if not (root and root:IsValid()) then return end
    local cls = ""
    pcall(function() cls = root:GetClass():GetFName():ToString() end)
    if cls ~= "CanvasPanel" then log("pins do mapa: raiz do mapa é %s, legenda desligada", cls); return end
    removeStale(root, "OutfitPins_MapLegend")
    local tree = c.map.WidgetTree
    local function text(size, color)
        local tb = construct("/Script/UMG.TextBlock", tree, "LegendText")
        tb.Font.Size = size
        tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
        tb:SetShadowOffset({ X = 2, Y = 2 })
        tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.9 })
        tb:SetVisibility(1)
        local s = root:AddChildToCanvas(tb)
        s:SetAutoSize(true)
        s:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
        s:SetAlignment({ X = 0, Y = 0.5 })
        s:SetZOrder(1000)
        return { w = tb, slot = s, shown = false }
    end
    local lg = { rows = {} }
    lg.title = text(LEGEND_TEXT, WHITE)
    lg.title.slot:SetPosition({ X = LEGEND_X, Y = LEGEND_Y })
    for i = 1, #CAT_ORDER do
        local im = construct("/Script/UMG.Image", tree, "LegendPin")
        im:SetColorAndOpacity(PINK)
        im:SetVisibility(1)
        local s = root:AddChildToCanvas(im)
        s:SetAutoSize(false)
        s:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
        s:SetAlignment({ X = 0.5, Y = 0.5 })
        s:SetZOrder(1000)
        if iconsOn() then
            s:SetSize({ X = LEGEND_ICON, Y = LEGEND_ICON }) -- ícone do jogo (pintado e escalado em updateLegend)
        else
            s:SetSize({ X = 18, Y = 18 })
            im:SetRenderTransformAngle(45)
        end
        local y = LEGEND_Y + i * LEGEND_ROW
        s:SetPosition({ X = LEGEND_X + 12, Y = y })
        local t = text(LEGEND_TEXT - 2, DIM)
        t.slot:SetPosition({ X = LEGEND_X + 34, Y = y })
        lg.rows[i] = { pin = { w = im, slot = s, shown = false }, text = t }
    end
    c.legend = lg
end

local function vis(e, on)
    if e.shown ~= on then e.shown = on; e.w:SetVisibility(on and 3 or 1) end
end

local function setText(e, s)
    if e.text ~= s then e.text = s; e.w:SetText(state.ktl:Conv_StringToText(s)) end
end

-- counts[cat] = quantos faltam nesta página; blocked = indisponíveis nesta página.
local function updateLegend(counts, total, blocked)
    if c.legend == nil then buildLegend() end
    local lg = c.legend
    if not lg then return end
    if total == 0 and blocked == 0 then
        vis(lg.title, false)
        for _, r in ipairs(lg.rows) do vis(r.pin, false); vis(r.text, false) end
        return
    end
    local title = string.format("Faltam aqui: %d", total)
    if blocked > 0 then title = title .. string.format("  (+%d indisponíveis)", blocked) end
    setText(lg.title, title)
    vis(lg.title, true)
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
            setText(r.text, string.format("%s  %d", state.word(cat), n))
            vis(r.pin, true)
            vis(r.text, true)
        end
    end
    for j = i + 1, #lg.rows do vis(lg.rows[j].pin, false); vis(lg.rows[j].text, false) end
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
    local acts = {}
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
    if catChanged or pin.tx ~= tx or pin.ty ~= ty or pin.k ~= k then
        pin.tx, pin.ty, pin.k = tx, ty, k
        local f = pin.iconic and state.icons.scale(cat) or SMALL[cat] or 1
        pin.im:SetRenderTranslation({ X = tx, Y = ty })
        pin.im:SetRenderScale({ X = k * f, Y = k * f })
    end
end

-- Metade do desenho antes da escala inversa aplicada a cada pino.
local function halfDrawing(pin)
    if pin.iconic then return ICON_SIZE * state.icons.VISIBLE * 0.5 end
    return PIN_SIZE * 0.7 * (SMALL[pin.cat] or 1)
end

-- PointerPosition e os pinos têm a mesma origem: o centro de Overlay_70. O ponteiro, como
-- os pinos, já herda o arraste e o zoom de ScaleBox_Marker. Só o raio de detecção encolhe
-- em coordenadas locais com o zoom, junto com o desenho do pino.
local function hover(map, k)
    local lb = c.label
    local px, py
    pcall(function() local v = map.PointerPosition; px, py = v.X, v.Y end)
    local hits = {}
    if px then
        for _, pin in ipairs(c.pins) do
            if pin.shown and pin.tx then
                local dx, dy = pin.tx - px, pin.ty - py
                local r = halfDrawing(pin) * k * HOVER_SLACK
                local d2 = dx * dx + dy * dy
                if d2 <= r * r then hits[#hits + 1] = { pin = pin, d2 = d2 } end
            end
        end
    end
    if #hits == 0 then
        if lb.shown then lb.shown = false; lb.w:SetVisibility(1) end
        return
    end
    table.sort(hits, function(a, b) return a.d2 < b.d2 end)
    local best = hits[1].pin
    local names = {}
    for i = 1, math.min(#hits, HOVER_MAX_NAMES) do names[#names + 1] = hits[i].pin.name or "?" end
    if #hits > HOVER_MAX_NAMES then names[#names + 1] = string.format("(+%d)", #hits - HOVER_MAX_NAMES) end
    local text = table.concat(names, "\n")
    if lb.text ~= text then lb.text = text; lb.w:SetText(state.ktl:Conv_StringToText(text)) end
    local x = c.halfW + best.tx + (halfDrawing(best) + 8) * k
    if lb.x ~= x or lb.y ~= best.ty or lb.k ~= k then
        lb.x, lb.y, lb.k = x, best.ty, k
        lb.w:SetRenderTranslation({ X = x, Y = best.ty })
        lb.w:SetRenderScale({ X = k, Y = k })
    end
    if not lb.shown then lb.shown = true; lb.w:SetVisibility(3) end
end

local recentBuilds, broken = {}, false
local function update(map)
    if broken or not (map and map:IsValid()) then return end
    -- Cada leitura de um objeto do jogo vira um objeto Lua novo, então "==" entre eles dá
    -- sempre falso: compare pelo endereço.
    if not (c and c.addr == map:GetAddress() and c.ov:IsValid()) then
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
        build(map, host)
    end
    local size = map.CurrentSize
    local k = (size and size > 0) and 1 / size or 1
    local now = os.clock()
    if now - lastFull < FULL_UPDATE then
        -- Só a escala (e, com ela, os nomes) muda entre recálculos (animação de zoom).
        for _, pin in ipairs(c.pins) do
            if pin.shown and pin.tx and pin.k ~= k then place(pin, pin.tx, pin.ty, k, pin.name, pin.cat) end
        end
        hover(map, k)
        return
    end
    lastFull = now

    local list = (state.enabled and state.currentMarkers()) or {}
    local alias = map.MapAlias:ToString()
    local vol = volumeFor(alias)
    local n, blocked = 0, 0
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
                    local pin = c.pins[n] or newPin()
                    place(pin, s * (m.y - vol.oy), -s * (m.x - vol.ox), k, state.name(m), cat)
                    show(pin, true)
                end
            end
        end
    end
    for i = n + 1, #c.pins do show(c.pins[i], false) end
    hover(map, k)
    if state.color and state.word then updateLegend(counts, n, blocked) end
end

-- Se o Tick do mapa acabar com dois ganchos (registrado de novo depois de uma troca de mapa,
-- num UE4SS que guarda o gancho pelo nome), a segunda chamada do mesmo quadro não faz nada.
local lastTickAt = -math.huge
local function onTick(ctx)
    local now = os.clock()
    if now - lastTickAt < 0.002 then return end
    lastTickAt = now
    local ok, err = pcall(function()
        if not state.worldReady or state.worldReady() then update(unwrap(ctx)) end
    end)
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
    local top = {}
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
    local prev = _G.OUTFITPINS_MAP_HOOKED -- endereço da função com gancho (true: cópia antiga, sem endereço)
    if prev == addr or prev == true then _G.OUTFITPINS_MAP_HOOKED = addr; return end
    -- O gancho chama a versão instalada mais recente (troca a quente pelo canal de dev).
    RegisterHook(MAP_TICK, function(ctx) local f = _G.OUTFITPINS_MAP_TICK; if f then f(ctx) end end)
    _G.OUTFITPINS_MAP_HOOKED = addr
    if prev then log("pins do mapa: o Tick do mapa mudou de endereço com a troca; gancho registrado de novo")
    else log("pins do mapa: ligados") end
end

function M.resetWorld()
    hooked = false
    c, lastFull, vols = nil, 0, {}
end

function M.install(sharedState)
    state = sharedState
    _G.OUTFITPINS_MAP_TICK = onTick
    wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    uwClass = StaticFindObject("/Script/UMG.UserWidget")
    GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    volClass = StaticFindObject("/Script/SB.SBWorldMapVolume")
end

return M
