-- Shows candidate icon textures from the game on the HUD for a screenshot, white and tinted with
-- a category colour. Run it again to remove the panel. Widgets are created and removed only inside
-- the compass tick (shared.pendingJob), never from the dev channel itself. Only textures that
-- devcmds/probe_icons.lua found loaded are used, so StaticFindObject never misses.
local ICONS = _G.COLLECTIBLEPINS_PREVIEW_LIST or {
    "Item/Scan/scan_can", "Item/Scan/scan_memorystick", "Item/Scan/scan_core", "Item/Scan/scan_exospine",
    "Item/Scan/scan_gear", "Item/Scan/scan_material", "Item/Scan/scan_etc", "Item/Scan/scan_card",
    "Album/Icons/Icon_Document", "Album/Icons/Icon_Memory", "Album/Icons/Icon_Passcode_Owend", "Album/Icons/Icon_Character",
    "Map/Pin/Icon_Pin_Box", "Map/Pin/Icon_Pin_Star", "Map/Pin/Icon_Pin_Puzzle", "Map/Pin/Icon_Pin_Monster",
    "Map/Pin/Icon_Pin_Heart", "Map/Map_Toast_IconBG", "Map/Icon_Map_Sub",
}
local TINT = { R = 1, G = 0.45, B = 0.78, A = 1 } -- rosa das roupas

shared.pendingJob = function()
    local old = _G.COLLECTIBLEPINS_ICON_PREVIEW
    if old and old:IsValid() then
        old:RemoveFromParent()
        _G.COLLECTIBLEPINS_ICON_PREVIEW = nil
        log("prévia de ícones removida")
        return
    end
    local root = _G.COLLECTIBLEPINS_UI_ROOT
    if not (root and root:IsValid()) then log("prévia de ícones: sem a bússola na tela"); return end
    local tree = root:GetOuter()
    local n = 0
    local function new(cls, name)
        n = n + 1
        return StaticConstructObject(StaticFindObject("/Script/UMG." .. cls), tree, FName(string.format("CollectiblePins_Prev_%s_%d_%d", name, os.time() % 100000, n)))
    end
    local panel = new("CanvasPanel", "Panel")
    local ps = root:AddChildToCanvas(panel)
    ps:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
    ps:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    ps:SetZOrder(1001)
    local bg = new("Image", "Bg")
    bg:SetColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.7 })
    local bs = panel:AddChildToCanvas(bg)
    bs:SetPosition({ X = 300, Y = 360 }); bs:SetSize({ X = 3240, Y = 1160 })
    local COLS, DX, DY, X0, Y0, S = 7, 450, 360, 380, 420, 120
    local missing = {}
    for i, rel in ipairs(ICONS) do
        local short = rel:match("([%w_]+)$")
        local tex = StaticFindObject("/Game/Art/UI/Texture/" .. rel .. "." .. short)
        local x = X0 + ((i - 1) % COLS) * DX
        local y = Y0 + math.floor((i - 1) / COLS) * DY
        if tex and tex:IsValid() then
            for k = 0, 1 do
                local im = new("Image", "Icon")
                im:SetBrushFromTexture(tex, false)
                if k == 1 then im:SetColorAndOpacity(TINT) end
                local s = panel:AddChildToCanvas(im)
                s:SetSize({ X = S, Y = S }); s:SetPosition({ X = x + k * (S + 30), Y = y })
            end
        else
            missing[#missing + 1] = short
        end
        local tb = new("TextBlock", "Name")
        tb.Font.Size = 22
        tb:SetText(shared.ktl:Conv_StringToText(i .. " " .. short))
        local ts = panel:AddChildToCanvas(tb)
        ts:SetAutoSize(true); ts:SetPosition({ X = x, Y = y + S + 12 })
    end
    _G.COLLECTIBLEPINS_ICON_PREVIEW = panel
    log("prévia de ícones: %d texturas%s", #ICONS - #missing, #missing > 0 and (", faltando: " .. table.concat(missing, " ")) or "")
end
out("prévia agendada para o próximo tick da bússola (rode de novo para remover)")
