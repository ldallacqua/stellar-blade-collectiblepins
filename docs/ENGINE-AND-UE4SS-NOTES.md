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
4. **Never call `ExecuteInGameThread` from inside the game thread** (inside another
   `ExecuteInGameThread` action or a hook callback). UE4SS appends to `m_game_thread_actions` while
   `process_event_hook` iterates that list with `remove_if` (LuaMod.cpp:3508) and then reads freed
   memory. A dev probe that queued 3000 calls from inside one crashed the game (HISTORY #25).
5. **Each `ExecuteInGameThread` call leaks the function passed to it** (§11). Pass the same
   pre-created function every time, never a new closure. Periodic reads (the live pass) run from
   the compass Tick hook through `shared.gameTick`. While that tick is stopped (game paused in a
   menu or reading a document), `main.lua` falls back to one `ExecuteInGameThread` per second.
6. **Make each mod's first `ExecuteInGameThread` call from the game thread**, in an InitGameState
   hook, and call it from nowhere before that. The first call registers a ProcessEvent callback
   without a lock. Made from a LoopAsync thread, it can reallocate the callback list while the
   game thread walks it: two mods doing their first call at the same moment crashed the game at
   start (HISTORY #26). `main.lua` and FrameProbe both do this (`primeGameThread`).
7. **LoopAsync threads run Lua in parallel with the game thread, in the same Lua state.** Seen in
   the perf runs: a 15 ms step of the save parse on a LoopAsync thread made no long frame.
   `collectgarbage("count")` sometimes returns nil, which Lua does only while a finalizer runs, so
   the collector was running on another thread. Code that reads a shared value from both sides must
   handle nil (`perf.lua`, `live.lua`).

## 2. Hooks

- `RegisterHook` on a Blueprint path (non-`/Script/`) gives a **post** callback. `Context` and
  params are `RemoteUnrealParam`: call `:get()`. `unwrap(v)` tries `v:get()` first.
- Registering a hook for a path that is not loaded yet fails. **Find the function only after you
  know its class is loaded**, e.g. the map tick only once `WB_GameMenu_Master_C` is on screen.
- Hooks cannot practically be unregistered. To hot-reload code behind a hook, register a thin
  wrapper that calls `_G.SOME_FUNCTION`, then swap `_G.SOME_FUNCTION`. `mappins.lua` does this with
  `_G.COLLECTIBLEPINS_MAP_TICK` and `_G.COLLECTIBLEPINS_MAP_HOOKED`. The latter holds the address of the
  hooked map Tick UFunction.
- Unverified: whether this build keys a Blueprint hook by the UFunction pointer or by its name.
  World travel can collect a widget or pawn class and load it again at another address. So
  `ui.lua` and `mappins.lua` check the Tick function again in each world. They register it
  again only if its address changed, and both ignore a second call in the same frame. A
  `pins do mapa: o Tick do mapa mudou de endereço` line after travel means the class was
  reloaded.
- **Coroutines created by the mod cannot call UE4SS functions.** `print` from inside one failed
  with `The lua state '0x...' has no instance inside lua_instances unordered map` (2026-12-06).
  Do only pure Lua inside a coroutine, and call `print`, game objects, etc. outside it.
  `savefile.lua` parses in a coroutine and logs/applies after it ends.
- The Lua `debug` library is available. `debug.getupvalue`/`setupvalue` on a module function can
  disable an old closure, e.g. replace its `onTick` upvalue with a no-op. This was used once to
  stop a leaking hot-loaded module.
- **The PlayerController's network RPCs never fire as hooks.** Registering works, but
  `ServerRequest_ZoneEnvChangeState`, `ClientBroadcast_ZoneEnvChangeState`,
  `ServerRequest_ItemBucketItemAdd`, `ClientBroadcast_ItemBucketItemAdd`, the achievement RPCs
  and `ServerRequest_ItemBucketRewardGroupDrop` logged nothing, even while a document was picked
  up (`devcmds/spy_rpcs.lua`, 2026-12-06). The game must call them without going through the
  hooked path. For live state, read `ASBZoneEnvActor.StateTagName` instead (§5, `live.lua`).
- **Never hook native engine sound functions.** A spy with native hooks on
  `GameplayStatics:PlaySound2D`, `SpawnSound2D`, `UserWidget:PlaySound` and
  `AudioComponent:Play`/`SetSound` **crashed the game** (2026-12-06) on the first map hover, right
  after the map's Blueprint `IconHover` hook fired (that one was fine). No dump was written.
- Hooks on **Blueprint** functions (script hooks) of the map worked: `WB_GameMenu_Map_C:IconHover`,
  `IconUnHover`, `IconHoveredEvent`, `IconUnhoveredEvent`, `PlayMoveSound`.
- During world travel, a cached object's `IsValid()` call can itself fault inside UE4SS
  if the object has already been released. The LoadMap pre hook clears Lua references
  before travel, including the icon texture cache (`icons.resetWorld`).
- **This UE4SS build delivers each LoadMap callback only to the first mod that registered
  it** (upstream issue #1142, fixed in Jan 2026 by PR #1143, long after 47477f8).
  `BPModLoaderMod` (enabled, loaded before CollectiblePins) registers `RegisterLoadMapPostHook`,
  so **our LoadMap post callback never runs**. Our LoadMap pre does run, because no earlier
  mod registers a pre hook. That is why the old guard stayed latched in Terras Áridas
  (`mapLoading=true` after Continue). Do not rely on LoadMap post. Enabling another mod with
  a LoadMap pre hook before CollectiblePins would also silence our pre; `main.lua` then falls back
  to InitGameState pre/post and to noticing the world change in its 1 s loop.
- Lua hooks available in this build (checked in game, 2026-12-06): LoadMap, InitGameState,
  BeginPlay and EndPlay pre/post, `RegisterHook`, `NotifyOnNewObject`. **No** EngineTick,
  AActorTick or GameViewportClientTick Lua hooks. `HookBeginPlay = 0` in the settings, so
  BeginPlay hooks do not fire.
- **Positive evidence that a new world finished loading:**
  `GameplayStatics:GetRealTimeSeconds(world)` returns the world's `RealTimeSeconds`. It
  advances only inside `UWorld::Tick` (also while paused) and starts at 0 for a new world.
  `UWorld::Tick` never runs inside `LoadMap`. So the same world seen advancing N seconds of
  its own clock has finished loading and has been ticking for N seconds. Read it from the
  persistent roots only: cached `UGameEngine` → `GameViewport` → `World`. The engine resets
  `GameViewport.World` through the world context before it collects the old world. Measured
  in Terras Áridas: about 1 ms per read. `main.lua` waits for 2 s of world clock
  (`SETTLE_SECONDS`), then for the usual 8 s before attaching the compass.
- Read no hook parameters in lifecycle callbacks. Each `ciclo:` log line records a callback or
  a world sample with the transition number and the seconds since it began.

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
| `StaticFindObject(path)`, found, **first lookup of that path in the session** | ~18 ms for an object that already exists in the loading screen; ~200–240 ms for one loaded with the world | Even for an object that has been loaded for a long time. A miss costs 120–230 ms in the loading screen, more later. Do first lookups in the loading screen (`main.lua` `prewarmLoading`); see docs/PERFORMANCE.md. |
| `StaticFindObject(path)`, found, later lookups | ~0 | |
| `LoadAsset(path)` of an already loaded asset | ~21 ms | Does not make the next `StaticFindObject` of that path cheap. Never during a load (§6). |
| `StaticFindObject(actor path)` (a level actor, found) | ~344 ms | Not cheap for actors: use `GetAllActorsOfClass` and compare names. |
| `WidgetBlueprintLibrary:GetAllWidgetsOfClass(pc, out, cls, true)` | ~0.1 ms | Top-level widgets only. Out items are `RemoteUnrealParam`. |
| `GameplayStatics:GetAllActorsOfClass(pc, cls, out)` | ~0.3 ms + ~4 µs per actor taken out of the list | Used for `SBWorldMapVolume` and `SBZoneEnvActor` (180 actors in Xion; 308 in Terras Áridas, ~1.7 ms). **Reuse one out table per call site** (§11). |
| Reading `EnvSpawnAlias` + `StateTagName` + location of 180 env actors | 13 ms | `live.lua` spreads the names over ticks and reads states only near the player. |
| `actor:GetActorBounds(false, o, e, false)` | ~0 | Pass Lua tables as out params. |
| `panel:RemoveChildAt(i)` from the end | ~0.1 ms each | 29k removals took about 2 s in batches. |
| `DataTableFunctionLibrary:GetDataTableColumnAsString` (all columns) | 0.2–2 s per table | AchievementTable, 2751 rows, took 1.9 s. |

Per-call costs from `devcmds/probe_costs.lua` and `probe_rootloc.lua` (Terras Áridas,
2026-12-06). **A UFunction call costs more on a bigger class** (the function is looked up by name),
while a property read is cheap anywhere:

| Call | Cost | Use instead |
|---|---|---|
| `pawn:K2_GetActorLocation()` (player character) | 514 µs | `pawn.RootComponent.RelativeLocation` when the root has no valid `AttachParent`: same value, ~18 µs with the check |
| `envActor:K2_GetActorLocation()` | 110 µs | Same as above |
| `pc:GetControlRotation()` | 160 µs | `cm.CameraCachePrivate.POV.Rotation` |
| `cm:GetCameraRotation()` / `cm:GetCameraLocation()` | 71 µs each | `cm.CameraCachePrivate.POV` once, then `.Location` and `.Rotation`: 18 µs for both, same values |
| `GS:GetPlayerController(viewport, 0)`, `GS:GetPlayerCameraManager(pc, 0)` | 31 µs | Fine at a few Hz |
| `KismetTextLibrary:Conv_StringToText(s)` | 22 µs | Set texts only when they change |
| An object property read (`p.Pawn`) | 4–5 µs, ~240 B of garbage | |
| `GetAllActorsOfClass(SBZoneEnvActor)`, 308 actors | 280 µs, 79 KB of garbage | Plus `:get()` and `GetAddress()` on each: 1.72 ms, 153 KB in total |
| `collectgarbage("collect")`, 9.7 → 2.2 MB | 3 ms | |

## 5. Reading properties safely

- Generic reads `obj[name]` on arbitrary property types **crashed UE4SS**. This happened in
  `UE4SS.dll`, reading near address 0x18, during a widget-tree probe.
- **Only read** Float, Int, Bool, Name, Byte, Enum, Double and UInt32, plus known structs such as
  `RenderTransform`, `FMargin`, `FVector`, `Brush.ImageSize`.
- Iterate the properties of a class with `cls:ForEachProperty(function(p) ... end)` and check
  `p:GetClass():GetFName()` before reading.
- **Live state of world objects:** `/Script/SB.SBZoneEnvActor` has `EnvSpawnAlias` (FName, the
  ZoneEnvSpawn row = our marker id, e.g. `Xion_10_EnvS_206`) and `StateTagName` (FName, current
  state). Both read fine. Seen in Xion (2026-12-06): uncollected documents `Off` (some start
  `On`), read documents `On` (the record completes on `CallPuzzle`, which is transient), boxes
  `Close`, a puzzle chest `WaitPuzzle`.
- A loose regular can can be a separate `BP_Item_Can_C` actor from the marker's
  `SBZoneEnvActor`. Known typed reads on `SBItem`: `Arguemnts` is a `TArray<FName>`,
  `bHidden` a Bool and `ShowInteractionRemainTime` a Float. On Dionísio C pickup, the
  item became hidden with the timer running for about 300 ms. It left the world actor
  list before its existing wrapper became invalid. Fada's marker actor stayed valid and
  `Off` through its pickup.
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
- **The in-memory read is unreliable** (2026-12-06, new code in game):
  - after Continue from the Lobby, only the stub `SBSaveGame_2147482636` existed (`env=18`), at
    12 s and again at ~40 s;
  - the phone-call autosave was not seen by the 1 s context polling, so it is shorter than 1 s.
- **Since 2026-12-06 the mod reads the save FILE** (`savefile.lua`). The in-memory read is only a
  fallback, for when the file is not found.
  - Path: `%LOCALAPPDATA%\SB\Saved\SaveGames\<SteamID64>\StellarBladeSave00.sav` (~3.4 MB). The
    folder is found without listing directories: `SaveGames\steam_autocloud.vdf` holds
    `"accountid" "<N>"`, and SteamID64 = 76561197960265728 + N. **Never log or commit the path
    or the id.**
  - The file starts with `EVAS`, then a normal `GVAS` header. `PlayTime` and `DateTime` are
    about 200 KB before the end, so the last 256 KB change on every save.
  - Parsing: `string.find(data, Name..Type, init, true)` for the exact FString pairs of the 8
    properties that matter, then `string.unpack` right after them (value layouts in the comments
    of `savefile.lua`, same as `savestate.js`). 6156 events, sorted by position, then a small
    state machine. Measured in game: read 6–10 ms, parse 18 ms in total, longest step 10 ms.
  - **Sharing risk:** UE4 opens the save for writing with share mode 0. If our handle is open at
    that moment, the game's save fails. So the mod opens the file for only about 0.3 ms every
    5 s (size + last 256 KB). It reads the whole file only after the size or tail changed and
    then stayed the same for one more probe. While the game is writing, our open fails and we
    retry later.
  - The same object name can appear in several zones (41 names in the test save). Only one
    marker is affected: `DED20_EnvS_046` has one entry with a position and one at 0,0,0. The
    entry with a real position wins.
  - Verified: `devcmds/test_savefile.lua` gives the same lines as `savestate.js`, except extra
    positions of duplicate non-marker names. It also gives Xion 42 / 25 / 2, the same as
    `donecheck.js`.

## 8. Widgets: construction recipes that work

```lua
local w = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), hud.WidgetTree,
                                FName("CollectiblePins_Text_<unique>"))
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
- **Game textures on our widgets:** `image:SetBrushFromTexture(tex, false)` keeps the brush size
  (the slot size in a canvas, or `SetBrushSize` in an overlay) and works inside a Tick.
  `SetColorAndOpacity` multiplies the texture, so white icons take any colour, but already
  coloured ones (the blue `Map/Pin/*`) get muddy. Get textures with `StaticFindObject` on the
  exact path, only if they are already loaded. Our widget then holds a reference, so GC keeps
  the texture.
- **Loaded in a world without opening any menu** (2026-12-06, `devcmds/probe_icons.lua`: one
  `FindAllOf("Texture2D")`, 8789 textures, 486 ms; 1830 under `/Art/UI/`):
  - `/Game/Art/UI/Texture/Item/Scan/scan_*`: can, memorystick, core, exospine, gear, material,
    card, etc. These are white glyphs on a baked black square.
  - `Album/Icons/Icon_Document`, `Icon_Memory`, `Icon_Passcode_Owend`, `Icon_Character`:
    white glyphs on transparent.
  - `Map/Pin/Icon_Pin_*` (Box, Puzzle, Star, Monster, Heart, ...), light blue.
  - `HUD/WhiteRoundBox` (a white rounded square, good as a tintable backing),
    `Map/Map_Toast_IconBG` (hexagon outline), `Item/CommonIcon/icon_location` (pin shape).
  - **Not loaded:** the inventory item icons (`Item/Icon_Item_Can`, `Item/BodyCore`, ...),
    since `ItemTable.Asset2D` is a soft reference. Also `Album/Icons/Icon_etc`, even though
    `FindAllOf` listed it: `StaticFindObject` missed it (~0.4 s each time).
- `devcmds/preview_icons.lua` shows a list of textures on the HUD, white and tinted, for a
  screenshot, and a second run removes them.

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
- Prefer property reads to UFunction calls on the hot path (§4).
- Recompute only when the inputs changed. `tracker.version()` changes with every tracker change;
  the compass selection and the map pin list are keyed by it.
- Every Lua allocation brings the next collection closer, and the collection runs on whichever
  thread allocates next, often the game thread:
  - pass static functions to `pcall`, never a new closure;
  - reuse tables, and empty them before handing them back to the game;
  - do not keep tables of game wrappers between passes, or they reach the old generation (§11).
- Spread one-time work over frames:
  - the first map pin build: 12 new pins per frame;
  - rescaling during the zoom animation: 40 pins per frame.
- Measure with `perf.lua` and FrameProbe (docs/PERFORMANCE.md) before and after.

## 11. Memory: what this UE4SS keeps forever

Measured on 2026-12-06 (`devcmds/test_outparam_leak.lua`, a heap probe run before and after
`collectgarbage("collect")` twice, and the UE4SS source of 47477f8). The mod's Lua heap had
reached 336 MB in Terras Áridas, and incremental GC steps of up to 113 ms landed inside a live pass
(Lua 5.4 sweep work counts objects, so a bloated heap makes every allocation burst pay for a long
sweep).

| What | Retained | Rule |
|---|---|---|
| Array out param (`GetAllActorsOfClass`, `GetAllWidgetsOfClass`): a new Lua table per call | The table and everything UE4SS put in it, forever: ~85 KB per call for 308 actors | One fixed table per call site, emptied (`for i = #t, 1, -1 do t[i] = nil end`) before each call. Then 0 KB per call after the first fill. |
| `ExecuteInGameThread(fn)` | `fn` stays in the Lua registry: `luaL_ref` for the function is never released (only the thread ref is, LuaMod.cpp ~3528). A new closure per call kept ~170–330 bytes | Always pass the same function, created once. Then only a ~16-byte registry slot per call. |
| `RegisterHook` callback dispatch | Nothing measurable | |
| Garbage (not retained) per `GetAllActorsOfClass` with a reused table, 308 actors | 77 KB for the list, +72 KB for `:get()` on every item, +12 KB for an address map (`devcmds/probe_alloc.lua`) | Ask for the list only when needed (`live.lua` reads only new addresses at reindex). |
| Struct input params (tables passed by value) | Nothing measurable | |

After the fixes: heap ~2 MB; longest live pass ~9–12 ms (was 113 ms); growth 0.02–0.03 KB/s in the
Lobby and 0.00–0.18 KB/s idle in a world. `live.stats()` keeps the longest pass with the KB the GC freed
during it (`maxGcFreedKB`), so a GC spike shows up there (`devcmds/live_cost.lua`); measure the
heap with `devcmds/heap_now.lua`.

What remains is GC work, not a leak: the default incremental GC finishes a whole cycle inside the
pass that allocates (a 308-actor list is ~160 KB of garbage), so the longest pass is ~9–12 ms once per
cycle. Lowering the step multiplier to 25 or 5 did not spread it (measured). The lever that works is
allocating less: `live.lua` asks for the list only when it needs one.

**Generational collector (since 2026-12-06).** `main.lua` runs Lua's generational collector
(`out/gc.txt` = `incremental` switches back, for comparison):
- With the incremental collector the mod saw 6–7 MB cycles finishing inside one frame (~14 ms).
- Generational mode set when the mod loads made bad early majors (8.5 and 6.2 MB), because the
  setup data was still young. `restartGc` re-enters generational mode after the first compass
  build, and collections stay at 1–4 MB.
- Anything held across several minor collections is promoted to the old generation and freed only
  by a major collection:
  - the live reader's lists, now released after each pass (HISTORY #28);
  - the ~5 MB save string while it is parsed over several steps (docs/PERFORMANCE.md, "Known
    remaining costs").

Never retain wrappers of game objects across ticks either: streaming and GC can free the object, and
even `IsValid()` on a freed one crashes UE4SS (HISTORY #23). Keep the address, and get the object
again from a fresh actor list.
