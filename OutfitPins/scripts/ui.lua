-- OutfitPins ui: bússola de colecionáveis feita com widgets UMG dentro do HUD do próprio jogo
-- (WB_MainHUD_Master_C). Some junto com o HUD em menus e cenas. Cada pino é o ícone do próprio
-- jogo para a categoria (icons.lua), na cor da categoria (labels.lua), só o ícone, sem fundo.
-- Cada ícone é escalado para ter o mesmo tamanho visível (icons.scale). Sem os ícones, um
-- quadrado colorido.
-- Custo por atualização: algumas chamadas ao jogo, só quando algo mudou. Nada de varrer
-- todos os objetos do jogo, a não ser para achar o HUD uma vez (e de novo se ele sumir).
local M = {}

local HUD_CLASS = "WB_MainHUD_Master_C"
local PINK = { R = 1.0, G = 0.45, B = 0.78, A = 1.0 }
local WHITE = { R = 1.0, G = 1.0, B = 1.0, A = 0.95 }
local DIM = { R = 0.85, G = 0.85, B = 0.9, A = 0.8 }
local BG = { R = 0.02, G = 0.02, B = 0.05, A = 0.45 }

local BAR_W, BAR_H, BAR_Y = 560, 20, 92
-- Pinos: tamanho-base (o mais perto e os outros); o desenho ocupa icons.VISIBLE disso.
local PIN_NEAR, PIN_OTHER = 32, 24
local SQUARE = 0.6 -- quadrado colorido (sem ícones), em relação ao tamanho-base

local state
local hudw, W
local nextFind, nextPc = 0, 0
local pc
local uid = 0
local ktl, wll
local errCount = 0

local function new(path, name)
    uid = uid + 1
    local c = StaticFindObject(path)
    return StaticConstructObject(c, hudw.WidgetTree, FName(string.format("OutfitPins_%s_%d_%d", name, os.time() % 100000, uid)))
end

local function place(slot, anchorX, alignX, alignY)
    slot:SetAnchors({ Minimum = { X = anchorX, Y = 0 }, Maximum = { X = anchorX, Y = 0 } })
    slot:SetAlignment({ X = alignX, Y = alignY })
end

local function addText(parent, size, color, anchorX, alignX)
    local tb = new("/Script/UMG.TextBlock", "Text")
    tb.Font.Size = size -- antes de entrar na tela, para valer na construção do widget
    tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    tb:SetShadowOffset({ X = 1.5, Y = 1.5 })
    tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.85 })
    tb:SetVisibility(3)
    local slot = parent:AddChildToCanvas(tb)
    slot:SetAutoSize(true)
    place(slot, anchorX, alignX, 0.5)
    return { w = tb, slot = slot, shown = true }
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
    local tex = icons and icons.ready() and icons.texture(cat)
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

-- Escala: os tamanhos acima são para 1080 de altura. A interface do jogo é feita para 4K
-- (escala 1.0 em 2160), então medimos a altura útil do HUD e escalamos tudo.
local K = 1

local function build(p)
    local vs, sc = wll:GetViewportSize(p), wll:GetViewportScale(p)
    K = (sc and sc > 0 and vs and vs.Y > 0) and (vs.Y / sc) / 1080 or 1
    local canvas = hudw.WidgetTree.RootWidget
    -- O mesmo HUD pode sobreviver à troca de mapa. Retira apenas um painel nosso antigo.
    for i = canvas:GetChildrenCount() - 1, 0, -1 do
        local child = canvas:GetChildAt(i)
        if child and child:IsValid() and child:GetFName():ToString():match("^OutfitPins_Root_") then
            canvas:RemoveChildAt(i)
        end
    end
    local root = new("/Script/UMG.CanvasPanel", "Root")
    root:SetVisibility(3)
    local rs = canvas:AddChildToCanvas(root)
    rs:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
    rs:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    rs:SetZOrder(1000)
    W = { root = { w = root, slot = rs, shown = true }, pins = {} }
    W.bar = addBox(root, BG, BAR_W * K, BAR_H * K, 0.5)
    setPos(W.bar, 0, BAR_Y * K)
    W.tick = addBox(root, DIM, 2 * K, BAR_H * 0.5 * K, 0.5)
    setPos(W.tick, 0, (BAR_Y - BAR_H * 0.25) * K)
    -- Do mais longe para o mais perto: o pino 1 (o mais perto, maior) fica por cima.
    for i = 4, 1, -1 do
        local s = ((i == 1) and PIN_NEAR or PIN_OTHER) * K
        local pin = addBox(root, PINK, s * SQUARE, s * SQUARE, 0.5)
        pin.base = s
        W.pins[i] = pin
    end
    W.label = addText(root, math.floor(18 * K), WHITE, 0.5, 0.5)
    setPos(W.label, 0, (BAR_Y - BAR_H - 8) * K) -- acima do ícone mais perto
    W.header = addText(root, math.floor(13 * K), DIM, 0.5, 0.5)
    setPos(W.header, 0, (BAR_Y + BAR_H + 2) * K)
    _G.OUTFITPINS_UI_ROOT = root
end

-- O HUD do jogo é achado com WidgetBlueprintLibrary.GetAllWidgetsOfClass só entre os
-- widgets na tela (feito em C++ pelo jogo, barato), e guardado. FindAllOf do UE4SS travaria
-- a tela ~400 ms. Procura de novo só se o guardado deixar de existir, a cada 10 s no máximo.
local HUD_CLASS_PATH = "/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master_C"
local hudClass, wbl

local function inViewport(w)
    local ok, v = pcall(function() return w:IsInViewport() end)
    return ok and v
end

-- Os itens da lista de saída vêm embrulhados (RemoteUnrealParam): o widget sai com :get().
local function unwrap(v)
    local ok, r = pcall(function() return v:get() end)
    if ok and r then return r end
    return v
end

local function findHud(p)
    if hudw and hudw:IsValid() then return inViewport(hudw) end
    hudw, W = nil, nil
    if os.time() < nextFind then return false end
    nextFind = os.time() + 10
    if not (hudClass and hudClass:IsValid()) then hudClass = StaticFindObject(HUD_CLASS_PATH) end
    if not (hudClass and hudClass:IsValid()) then return false end
    local found = {}
    wbl:GetAllWidgetsOfClass(p, found, hudClass, true)
    for _, v in ipairs(found) do
        local w = unwrap(v)
        if w and w:IsValid() then hudw = w; break end
    end
    if hudw and state.log then state.log("bússola presa ao HUD: %s", hudw:GetFName():ToString()) end
    return hudw ~= nil and inViewport(hudw)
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

local function fmtDist(cm)
    local m = cm / 100
    if m >= 1000 then return string.format("%.1f km", m / 1000) end
    return string.format("%d m", math.floor(m + 0.5))
end

local function hideAll()
    if W and W.root.w:IsValid() then show(W.root, false) end
end

local function update()
    if state.worldReady and not state.worldReady() then return end
    local list = state.enabled and state.currentMarkers() or nil
    if not list or #list == 0 then return hideAll() end
    local p = getPc()
    if not p then return hideAll() end
    local pawn = p.Pawn
    if not pawn or not pawn:IsValid() then return hideAll() end
    if not findHud(p) then return end
    if not W then build(p) end

    local ploc = pawn:K2_GetActorLocation()
    local cm = p.PlayerCameraManager
    local camLoc, camRot = ploc, p:GetControlRotation()
    if cm and cm:IsValid() then camLoc, camRot = cm:GetCameraLocation(), cm:GetCameraRotation() end
    local yaw = math.rad(camRot.Yaw)

    local items, remaining, blocked = {}, 0, 0
    for _, m in ipairs(list) do
        if not state.isDone(m) then
            if state.isBlocked and state.isBlocked(m) then blocked = blocked + 1
            else
                remaining = remaining + 1
                if m.x then
                    local dx, dy, dz = m.x - ploc.X, m.y - ploc.Y, m.z - ploc.Z
                    items[#items + 1] = { m = m, dist = math.sqrt(dx * dx + dy * dy + dz * dz) }
                end
            end
        end
    end
    if remaining == 0 and blocked == 0 then return hideAll() end
    show(W.root, true)
    table.sort(items, function(a, b) return a.dist < b.dist end)

    local header = string.format("Colecionáveis aqui: %d", remaining)
    if blocked > 0 then header = header .. string.format("  (+%d indisponíveis)", blocked) end
    setText(W.header, header)

    local half = (BAR_W / 2 - 8) * K
    for i = 1, 4 do
        local e = items[i]
        local pin = W.pins[i]
        if e and i <= (state.maxShown or 4) then
            local m = e.m
            local rel = math.atan(m.y - camLoc.Y, m.x - camLoc.X) - yaw
            rel = (rel + math.pi) % (2 * math.pi) - math.pi
            local t = rel / (math.pi / 2) -- -1..1 dentro de ±90°; positivo = à direita
            local edge = t < -1 and "<" or (t > 1 and ">" or nil)
            t = math.max(-1, math.min(1, t))
            setPos(pin, t * half, BAR_Y * K)
            setCat(pin, state.category and state.category(m) or "outfit")
            show(pin, true)
            if i == 1 then
                local label = state.name(m) .. "  " .. fmtDist(e.dist)
                if edge == "<" then label = "< " .. label elseif edge == ">" then label = label .. " >" end
                setText(W.label, label)
                show(W.label, true)
            end
        else
            show(pin, false)
            if i == 1 then show(W.label, false) end
        end
    end
end

function M.remove()
    local root = _G.OUTFITPINS_UI_ROOT
    if root and root:IsValid() then pcall(function() root:RemoveFromParent() end) end
    _G.OUTFITPINS_UI_ROOT = nil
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

local function onTick()
    local now = os.clock()
    if now - lastTick < TICK_INTERVAL then return end
    lastTick = now
    local job = state.pendingJob
    if job then
        state.pendingJob = nil
        local ok, err = pcall(job)
        if not ok and state.log then state.log("tarefa no tick falhou: %s", tostring(err)) end
    end
    local ok, err = pcall(update)
    if not ok then
        errCount = errCount + 1
        if errCount <= 5 and state.log then state.log("bússola erro: %s", tostring(err)) end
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
    local hud = nil
    pcall(function() if findHud(p) then hud = hudw end end)
    local cands = {
        { p.Pawn, "ReceiveTick" },
        { p, "ReceiveTick" },
        { p.PlayerCameraManager, "ReceiveTick" },
        { hud, "Tick" },
    }
    for _, c in ipairs(cands) do
        local ok, fpath, f = pcall(bpFunction, c[1], c[2])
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
    hudw, hudClass, W, pc, hookFn, hookPath = nil, nil, nil, nil, nil, nil
    nextFind, nextPc = 0, 0
    _G.OUTFITPINS_UI_ROOT = nil
end

function M.hasTick() return hookFn ~= nil and hookFn:IsValid() end

function M.install(sharedState)
    state = sharedState
    ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
    wll = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
end

return M
