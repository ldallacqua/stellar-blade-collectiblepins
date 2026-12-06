-- OutfitPins mappins: losangos rosa no mapa do jogo (menu > Mapa) nas caixas de roupa que
-- faltam no mundo atual, com o nome da roupa ao lado.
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
local PIN_SIZE = 36
local LABEL_SIZE = 26
local FULL_UPDATE = 0.2 -- s entre recálculos da lista (o mapa é estático)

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

local function construct(path, outer, name)
    uid = uid + 1
    return StaticConstructObject(StaticFindObject(path), outer, FName(string.format("OutfitPins_Map%s_%d_%d", name, os.time() % 100000, uid)))
end

local function build(map)
    local host = map.Overlay_Active:GetParent()
    local ov = construct("/Script/UMG.Overlay", map.WidgetTree, "Root")
    ov:SetVisibility(3)
    local slot = host:AddChildToOverlay(ov)
    slot:SetHorizontalAlignment(0)
    slot:SetVerticalAlignment(0)
    -- O container tem o tamanho da imagem Image_ForSizeDummy; o centro dele é a origem das
    -- posições. Os nomes ficam alinhados à esquerda (a largura do texto não é conhecida), então
    -- precisam da metade da largura do container.
    local halfW = 1820
    pcall(function() local x = map.Image_ForSizeDummy.Brush.ImageSize.X; if x and x > 0 then halfW = x / 2 end end)
    c = { map = map, addr = map:GetAddress(), ov = ov, pins = {}, alias = nil, halfW = halfW }
end

local function newPin()
    local tree = c.map.WidgetTree
    local im = construct("/Script/UMG.Image", tree, "Pin")
    im:SetColorAndOpacity(PINK)
    pcall(function() im:SetBrushSize({ X = PIN_SIZE, Y = PIN_SIZE }) end)
    im:SetVisibility(3)
    local s = c.ov:AddChildToOverlay(im)
    s:SetHorizontalAlignment(2)
    s:SetVerticalAlignment(2)
    im:SetRenderTransformAngle(45)
    local tb = construct("/Script/UMG.TextBlock", tree, "Label")
    tb.Font.Size = LABEL_SIZE
    tb:SetColorAndOpacity({ SpecifiedColor = WHITE, ColorUseRule = 0 })
    tb:SetShadowOffset({ X = 2, Y = 2 })
    tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.9 })
    tb:SetVisibility(3)
    local s2 = c.ov:AddChildToOverlay(tb)
    s2:SetHorizontalAlignment(1) -- esquerda
    s2:SetVerticalAlignment(2)
    tb:SetRenderTransformPivot({ X = 0, Y = 0.5 }) -- a escala de zoom encolhe a partir da esquerda
    local pin = { im = im, tb = tb, shown = true }
    c.pins[#c.pins + 1] = pin
    return pin
end

local function show(pin, on)
    if pin.shown ~= on then
        pin.shown = on
        local v = on and 3 or 1
        pin.im:SetVisibility(v)
        pin.tb:SetVisibility(v)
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

local function place(pin, tx, ty, k, text)
    if pin.text ~= text then pin.text = text; pin.tb:SetText(state.ktl:Conv_StringToText(text)) end
    if pin.tx ~= tx or pin.ty ~= ty or pin.k ~= k then
        pin.tx, pin.ty, pin.k = tx, ty, k
        pin.im:SetRenderTranslation({ X = tx, Y = ty })
        pin.im:SetRenderScale({ X = k, Y = k })
        pin.tb:SetRenderTranslation({ X = c.halfW + tx + (PIN_SIZE * 0.75 + 6) * k, Y = ty })
        pin.tb:SetRenderScale({ X = k, Y = k })
    end
end

local recentBuilds, broken = {}, false
local function update(map)
    if broken then return end
    -- Cada leitura de um objeto do jogo vira um objeto Lua novo, então "==" entre eles dá
    -- sempre falso: compare pelo endereço.
    if not (c and c.addr == map:GetAddress() and c.ov:IsValid()) then
        -- Trava de segurança: recriar várias vezes seguidas é bug; para em vez de empilhar widgets.
        local now = os.clock()
        table.insert(recentBuilds, now)
        if #recentBuilds > 5 then table.remove(recentBuilds, 1) end
        if #recentBuilds == 5 and now - recentBuilds[1] < 10 then
            broken = true
            log("pins do mapa: recriados demais, desligados até reiniciar o jogo")
            return
        end
        build(map)
    end
    local size = map.CurrentSize
    local k = (size and size > 0) and 1 / size or 1
    local now = os.clock()
    if now - lastFull < FULL_UPDATE then
        -- Só a escala muda entre recálculos (animação de zoom).
        for _, pin in ipairs(c.pins) do
            if pin.shown and pin.tx and pin.k ~= k then place(pin, pin.tx, pin.ty, k, pin.text) end
        end
        return
    end
    lastFull = now

    local list = (state.enabled and state.currentMarkers()) or {}
    local alias = map.MapAlias:ToString()
    local vol = volumeFor(alias)
    local n = 0
    if vol then
        local s = map.ImageSize / (2 * vol.ex)
        for _, m in ipairs(list) do
            if m.x and m.z and not state.isDone(m) and not state.isBlocked(m)
                and math.abs(m.x - vol.ox) <= vol.ex and math.abs(m.y - vol.oy) <= vol.ey
                and math.abs(m.z - vol.oz) <= vol.ez + ZMARGIN then
                n = n + 1
                local pin = c.pins[n] or newPin()
                place(pin, s * (m.y - vol.oy), -s * (m.x - vol.ox), k, state.name(m))
                show(pin, true)
            end
        end
    end
    for i = n + 1, #c.pins do show(c.pins[i], false) end
end

local function onTick(ctx)
    local ok, err = pcall(function() update(unwrap(ctx)) end)
    if not ok then
        errCount = errCount + 1
        if errCount <= 5 then log("pins do mapa: erro: %s", tostring(err)) end
    end
end

-- Chamado a cada segundo pelo laço principal. O gancho no Tick do mapa é registrado na
-- primeira vez que o menu do jogo está aberto (aí a classe do mapa certamente já carregou;
-- procurar um caminho que ainda não existe custa ~0,4 s, então nunca tentamos às cegas).
function M.attach(p)
    if hooked then return end
    if _G.OUTFITPINS_MAP_HOOKED then hooked = true; return end -- já registrado nesta sessão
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
    -- O gancho chama a versão instalada mais recente (troca a quente pelo canal de dev).
    RegisterHook(MAP_TICK, function(ctx) local f = _G.OUTFITPINS_MAP_TICK; if f then f(ctx) end end)
    _G.OUTFITPINS_MAP_HOOKED = true
    log("pins do mapa: ligados")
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
