# Engine and UE4SS notes: rules that keep the game from crashing

Environment:
- **Game:** Stellar Blade on PC (Steam app 3489700), Unreal Engine 4.26, exe
  `SB-Win64-Shipping.exe`.
- **UE4SS:** v3.0.1 Beta #0 (Git SHA 47477f8), Lua 5.4.

Everything below was learned by crashing or freezing the game and then analysing the minidump or
measuring.

## 1. Threading and when you may touch widgets

1. **`ExecuteInGameThread` runs your callback inside `ProcessEvent` of whatever UFunction the game
   happens to be executing.** That can be in the middle of UI painting.
   - Changing UMG widgets there crashed the game when a menu opened or closed.
   - The minidump stack showed `UCanvasPanelSlot::execSetPosition` called from UE4SS's
     `ExecuteInGameThread`.
   - `LoopAsync` and key binds go through the same path. **Do not modify widgets from them.**
2. **Modify widgets only inside a Blueprint Tick hook.** This is the same moment the game updates
   its own widgets. Hooks used:
   - Player character tick:
     `/Game/Art/Character/PC/CH_P_EVE_01/Blueprints/CH_P_EVE_01_Blueprint.CH_P_EVE_01_Blueprint_C:ReceiveTick`.
     It stops while the game is paused in menus, which is exactly when the HUD is hidden.
   - Map widget tick:
     `/Game/Art/UI/Widget/GameMenu/Map/WB_GameMenu_Map.WB_GameMenu_Map_C:Tick`. It runs while the
     map is open.
   - Fallback candidates in `ui.lua`: PlayerController `ReceiveTick`, PlayerCameraManager
     `ReceiveTick`, HUD widget `Tick`.
3. Work that must touch game objects but not widgets, such as reading the save, can run from
   `ExecuteInGameThread`. The mod still queues the save read into the tick through
   `shared.pendingJob`, to be safe.

## 2. Hooks

- `RegisterHook` on a Blueprint path (non-`/Script/`) gives a **post** callback. `Context` and
  params are `RemoteUnrealParam`: call `:get()`. `unwrap(v)` tries `v:get()` first.
- Registering a hook for a path that is not loaded yet fails. **Find the function only after you
  know its class is loaded**, e.g. the map tick only once `WB_GameMenu_Master_C` is on screen.
- Hooks cannot practically be unregistered. To hot-reload code behind a hook, register a thin
  wrapper that calls `_G.SOME_FUNCTION`, then swap `_G.SOME_FUNCTION`. `mappins.lua` does this with
  `_G.OUTFITPINS_MAP_TICK` and `_G.OUTFITPINS_MAP_HOOKED`.
- The Lua `debug` library is available. `debug.getupvalue`/`setupvalue` on a module function can
  disable an old closure, e.g. replace its `onTick` upvalue with a no-op. This was used once to
  stop a leaking hot-loaded module.
- Native RPCs hooked for live tracking. Both work fine as hooks:
  - `/Script/SB.SBNetworkPlayerController:ServerRequest_ItemBucketItemAdd(inType, guid, alias)`
  - `/Script/SB.SBNetworkPlayerController:ServerRequest_ZoneEnvChangeState(guid, envName, stateTag)`
- `RegisterInitGameStatePostHook(gs)` gives the GameState on each map load. Then
  `GameplayStatics:GetPlayerController(gs, 0)` is a cheap way to get the PlayerController.

## 3. Object identity: never use `==`

**Every read of a UObject property returns a new Lua userdata wrapper. `a == b` is false even for
the same object.** Compare `a:GetAddress() == b:GetAddress()`.

This bug made `mappins.lua` think the map widget was new every frame. It rebuilt its overlay each
tick and stacked about 29,000 widgets, dropping FPS from 144 to 33. Fixed, and guarded by a rebuild
rate limit.

## 4. Costs, measured in game (the game is frozen while Lua runs)

| Call | Cost | Notes |
|---|---|---|
| `FindAllOf(cls)` / `FindFirstOf(cls)` | ~400–550 ms | Walks every UObject. Use rarely: one save read per load, and a PC fallback at most every 60 s. |
| `StaticFindObject(path)`, **path missing** | ~380 ms | Never probe blindly. Cache failures (`triedPath` in `ui.lua`). |
| `StaticFindObject(path)`, found | ~0 | |
| `WidgetBlueprintLibrary:GetAllWidgetsOfClass(pc, out, cls, true)` | ~0.1 ms | Top-level widgets only. Out items are `RemoteUnrealParam`. |
| `GameplayStatics:GetAllActorsOfClass(pc, cls, out)` | ~0 ms | Used for `SBWorldMapVolume`. |
| `actor:GetActorBounds(false, o, e, false)` | ~0 | Pass Lua tables as out params. |
| `panel:RemoveChildAt(i)` from the end | ~0.1 ms each | 29k removals took about 2 s in batches. |
| `DataTableFunctionLibrary:GetDataTableColumnAsString` (all columns) | 0.2–2 s per table | AchievementTable, 2751 rows, took 1.9 s. |

## 5. Reading properties safely

- Generic reads `obj[name]` on arbitrary property types **crashed UE4SS**. This happened in
  `UE4SS.dll`, reading near address 0x18, during a widget-tree probe.
- **Only read** Float, Int, Bool, Name, Byte, Enum, Double and UInt32, plus known structs such as
  `RenderTransform`, `FMargin`, `FVector`, `Brush.ImageSize`.
- Iterate the properties of a class with `cls:ForEachProperty(function(p) ... end)` and check
  `p:GetClass():GetFName()` before reading.
- TArray: `arr:ForEach(function(i, e) local v = e:get() end)`. TMap in a save:
  `map:ForEach(function(k, v) v:get() ... end)`.
- FText to string: `:ToString()`. FName from a string: `FName("x")`. Text from a Lua string:
  `KismetTextLibrary:Conv_StringToText(s)`.
- An enum ByteProperty reads as a **number**. To map numbers to names, use
  `StaticFindObject("/Script/SB.<EnumName>"):ForEachName(function(name, value) end)`, or
  `:GetNameByValue(v)`; both work (`devcmds/probe_enum.lua`).
  - Example: `ESBObjectState` is None 0, Enable 1, Disable 2, the save's `EnvActivate`.

## 6. Assets and loading

- **`LoadAsset` while a map is loading crashed the game** (`UE4SS.dll+0xd57188`, reading 0xf).
  Avoid `LoadAsset`. Use `StaticFindObject` on already-loaded objects. If you must load something,
  do it only in a world, idle, and tell the user.
- Earlier, in a stable world, the level harvest loaded sub-levels with `LoadAsset` and dumped
  actors, then ran `obj gc` (see DATA-PIPELINE). It worked, but it is heavy.

## 7. The save game in memory (timing matters)

- The full `SBSaveGame` object exists only for **about 20 s after entering a world**. It was found
  at 18–19 s and gone at 22 s (GC).
- **Reading it too early crashed** the game: at 6 s after entering
  (`UE4SS.dll+0x9b8605`, read of 0xffff…), and 3 s after the main menu. At 11 s it was fine.
- `PlayerController.CurrentLoadContext.SaveGameData` and `CurrentSaveContext.SaveGameData` are
  non-null **only while loading or saving**. Checking the pointer is cheap and safe.
- Current rule in `main.lua`: once per load, in a world with markers, with the pawn present, at
  least 9 s after entering, and with no load/save context for 3 consecutive seconds (about 12 s in
  total). Then one `FindAllOf("SBSaveGame")`.
  - A save with more than 100 env entries is the "full" one. The lobby/menu one is a stub.
  - Travel between maps does not re-read. Live hooks plus `out/collected.txt` cover it.
  - Since 2026-12-06: until a full save has been read since the Lobby, every load/save context
    that ends arms another attempt, with the same 3 s idle wait. Context transitions are logged.
- **The game also saves right after arriving in a world.** Seen on 2026-12-06: the save file's
  modification time matched the arrival in Xion from the Lobby. The read ran at 22 s and found
  only the stub, because the context was busy until about 19 s and then the 3 s wait ran out.
  The new context log will show how long this takes.
- `GameInstance.SaveObjectManager` (`SBSaveManager`) has `SaveObjectList`
  (`{SaveSlotName, SaveObjectType, SaveGameObject}`). Probed while idle in a world
  (`devcmds/probe_savemgr.lua`, 2026-12-06): the list was **empty**. The manager does not keep
  the save around and offers no way around the timing window.
- An alternative not tried: parse the save **file** (`%LOCALAPPDATA%\SB\Saved\SaveGames\
  <SteamID64>\StellarBladeSave00.sav`, ~3.4 MB GVAS) from Lua. It involves no engine objects
  and no crash risk, and it is updated on every save. Open problems:
  - finding the `<SteamID64>` folder without listing directories (`io.popen` would flash a
    console window);
  - parsing ~3.4 MB without holding the Lua lock for long, since hooks on the game thread wait
    for it. Use `string.find` with plain search, or split the work across ticks.
  - `tools/debug/savestate.js` shows what to extract.

## 8. Widgets: construction recipes that work

```lua
local w = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), hud.WidgetTree,
                                FName("OutfitPins_Text_<unique>"))
w.Font.Size = 18             -- set BEFORE adding it to a parent
w:SetColorAndOpacity({ SpecifiedColor = {R=1,G=1,B=1,A=1}, ColorUseRule = 0 })
local slot = canvas:AddChildToCanvas(w)       -- CanvasPanelSlot: SetAnchors/SetAlignment/SetPosition/SetSize/SetAutoSize
-- Overlay: overlay:AddChildToOverlay(w) -> OverlaySlot: SetHorizontalAlignment(0 fill,1 left,2 center,3 right)
-- Visibility: 0 Visible, 1 Collapsed, 2 Hidden, 3 HitTestInvisible, 4 SelfHitTestInvisible
-- Image: SetColorAndOpacity({R,G,B,A}), SetBrushSize({X,Y}), SetRenderTransformAngle(45) for a diamond
-- Render transform: SetRenderTranslation({X,Y}), SetRenderScale({X,Y}), SetRenderTransformPivot({X,Y})
```

- The HUD is `WB_MainHUD_Master_C`
  (`/Game/Art/UI/Widget/HUD/WB_MainHUD_Master.WB_MainHUD_Master_C`). Its `WidgetTree.RootWidget`
  is a CanvasPanel. The mod adds one full-screen CanvasPanel with ZOrder 1000.
- UI scale: the game's UI is authored for 2160p. `K = (viewportSize.Y / viewportScale) / 1080`.
- `TextBlock:GetDesiredSize()` returned 0 on a freshly created widget. Do not rely on it for
  layout. Use alignment instead, e.g. left-aligned text with pivot (0, 0.5).

## 9. Crash analysis

- The UE crash reporter's call stacks are useless (ntdll only). Use the minidump:
  `%LOCALAPPDATA%\SB\Saved\Crashes\UE4CC-*\UE4Minidump.dmp`.
- `node tools/debug/dmp.js <dmp>` prints the exception, the faulting module+offset and a heuristic
  stack.
- `node tools/debug/natives.js <SB-Win64-Shipping.exe> <rva>...` maps exe addresses to
  `execXxx` native thunks.
- Crashes inside `UE4SS.dll` have so far always been caused by our own Lua: a bad property read,
  `LoadAsset`, a too-early save read, or widget changes outside a tick.

## 10. Performance hygiene

- Do the work in ticks, throttled: the compass at 33 ms, the map full recompute every 0.2 s with
  per-tick scale only.
- Call a setter only when the value changed. Cache `shown`, `text`, position and scale per widget.
- Never leave a background watcher polling the game or the log aggressively. The user felt
  stutter from a watcher script once.
