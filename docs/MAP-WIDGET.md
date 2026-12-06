# The in-game world map widget and the world→map formula

## Widget tree

- While the game menu is open, `WB_GameMenu_Master_C` is a top-level widget. Find it with
  `GetAllWidgetsOfClass(pc, out, UserWidget, true)` and match the class name.
- Under it, the map page is a `WB_GameMenu_Map_C` instance named **`WB_Map_Set`**. Find it by
  walking `WidgetTree.RootWidget` / `GetChildrenCount` / `GetChildAt` / `GetContent`; see
  `devcmds/probe_map5.lua`.
- The map's tick, used as the safe update point:
  `/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C:Tick`.

Useful properties of `WB_Map_Set` (all safe scalar reads):

| Property | Meaning |
|---|---|
| `CurrentSize` | zoom: 1, 1.5 or 2.5 (`Size1..3`), animated between them |
| `CurrentPosX`, `CurrentPosY` | pan |
| `ImageSize` | 2160: map image size in map units |
| `MapAlias` | FName of the current map page, e.g. `Xion_Ground`, `Xion_UnderGround` |
| `IconOffSetX/Y` | 32 / 64 |
| `Overlay_Active`, `Overlay_Pool`, `ScaleBox_Map`, `ScaleBox_Marker`, `WB_Map_Me`, `Image_ForSizeDummy`, … | object properties |

Layout:
- `ScaleBox_Marker` sits in a canvas at pos (-1920, -1080), size 3840×2160. Its child
  `Overlay_70` holds:
  - `Image_ForSizeDummy`, 3640×2048, which sets the container size;
  - `Overlay_Active`, where the game's icons live;
  - `Overlay_Pool`, holding spare icons.
- **Pan and zoom** are applied as the render transform of `ScaleBox_Map` and `ScaleBox_Marker`:
  translation = CurrentPos, scale = CurrentSize.
- **Each icon** is centered in `Overlay_70` (alignment center/center). Its render translation is
  its map position, and its render scale is `1/CurrentSize`, so it keeps the same size on screen.

The mod adds its own `Overlay` to `Overlay_70` (the parent of `Overlay_Active`), fill-aligned:
- **Markers** (since 2026-12-06): one center-aligned `Image` per marker, the game's icon for the
  category (`icons.lua`), no backing, tinted with the category colour. Brush 54 px, render scale
  `icons.scale(cat)/CurrentSize` so every drawing looks the same size. Translation = map
  position. They follow drag and zoom for free. Without the game icons: a diamond (36 px, angle
  45°; boxes and chests ×0.65 / ×0.8).
- **Label, on hover only:** one `TextBlock` in a second Overlay added after the pins' Overlay,
  so it is drawn on top. Left-aligned, pivot (0, 0.5). Translation X =
  `halfW + tx + (half drawing + 8)*k`, where `halfW = Image_ForSizeDummy.Brush.ImageSize.X / 2`
  (1820) and `k = 1/CurrentSize`.
- Boxes and chests use the game's blue map-pin icons untinted.

## The map pointer and hover

- The map draws its own pointer, `WB_Map_Pointer` (`/Game/Art/UI/Widget/GameMenu/Map/WB_Map_Pointer.WB_Map_Pointer_C`),
  a crosshair with a tooltip panel (`CanvasPanel_Detail`). Its render translation equals the
  map's `PointerPosition` (Vector2D): **0 = screen center, 4K units**.
- Screen position (same space) of a point `(tx, ty)` of the icon container:
  `T + S * boxScale * (tx, ty)`, where T and S are the render translation and scale of
  `ScaleBox_Marker` (read `map.ScaleBox_Marker.RenderTransform` each tick). `boxScale` is the
  ScaleBox fitting the 3640×2048 container into 3840×2160: `min(1920/halfW, 1080/halfH)` ≈
  1.055, checked against a screenshot at zoom 1 (six outfit icons, within ~1 %).
  - Using `CurrentPosX/Y` and `CurrentSize` instead matched only at zoom 1: after a zoom change
    the user saw the hover stick to the old icon positions. **The RenderTransform version is
    deployed but not yet checked in game at zoom 1.5 / 2.5.** If it is still off, log
    `RenderTransform`, `CurrentPos`, `CurrentSize` and `PointerPosition` while hovering one of
    our pins at each zoom, and fit the formula.
- Map BP functions seen (`devcmds/probe_map_hover.lua`): `IconHover()` and `IconUnHover()`
  (no parameters), `IconHoveredEvent`, `IconUnhoveredEvent`, `PlayMoveSound`/`StopMoveSound`,
  `SyncPointerWithCursor`, `CursorOn`/`CursorOff`. Properties: `IsIconHovered`, `IsCursorOn`,
  `LastMouseCursorPosition`, `Movesound` (AudioComponent). The pointer has `OnFocus`/`OnDefocus`,
  `UnHover`, `HideDetail`, and the animations `focus`, `Detail_In`, `Detail_out`.
- Not done yet (next step, user decision 2026-12-06: "deixa esse do som pra depois"): the game's
  hover sound on our pins. Candidate: call `map:IconHover()` when the pointer enters one of our
  pins and `map:IconUnHover()` when it leaves, inside the map Tick. Test it carefully.
- **Legend** (since 2026-12-06): widgets added to `WidgetTree.RootWidget`, which is a
  `CanvasPanel` (checked in game), so they do not pan or zoom. Anchored top-left at (110, 530),
  below the area name and its decorative line, rows 40 apart, a 30 px icon per row. Checked
  with screenshots.
- When building, widgets named `OutfitPins_Map*` left in the container or the root by an older
  copy of the module (hot reload) are removed first (`removeStale`).
- Before building, `Overlay_Active` and its parent must be valid. The map Tick can run while the
  menu opens or closes without them, which used to give a nullptr error in `AddChildToOverlay`.

## World → map

Each map page has a world volume `/Script/SB.SBWorldMapVolume` whose `MapAlias` matches the
widget's `MapAlias`. Get its bounds with `GetActorBounds(false, origin, extent, false)`.

```
s  = ImageSize / (2 * extent.X)
tx =  s * (worldY - origin.Y)
ty = -s * (worldX - origin.X)      -- north (up) on the map is world +X
```

Verified to the pixel against `WB_Map_Me` (the player icon) and the RequestBoard icon.

| MapAlias | Volume origin | Volume extent |
|---|---|---|
| Xion_Ground | (-5020, 5200, 500) | (30586, 30586, 1600) |
| Xion_UnderGround | (34284, -1326, -34843) | (19293, 19293, 5000) |

A marker is shown on a page if it is inside the volume in X and Y, and within `extent.Z + 4000` in
Z. That margin is `ZMARGIN` in `mappins.lua`.

## Rules learned the hard way

- Update widgets only inside the map's Tick hook (see ENGINE notes).
- Remember the map widget **by address** (`GetAddress()`), not by `==`. Rebuilding the overlay
  every frame leaked about 29,000 widgets.
- Keep the rate-limit guard: 5 rebuilds in under 10 s disables the pins until restart.
- When removing stale children, go from the end with `RemoveChildAt`.
