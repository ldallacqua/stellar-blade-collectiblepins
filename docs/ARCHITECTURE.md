# Architecture of the mod

```
main.lua ── dofile ──► outfit_db.lua (→ collect_db.lua)   markers per world
   │                    tracker.lua    collected state
   │                    ui.lua         compass (HUD)
   │                    mappins.lua    map pins
   └── shared table: { enabled, maxShown, log, name(m), isDone(m), isBlocked(m),
                       currentMarkers(), worldPath(), getPc(), ktl, pendingJob }
```

## main.lua

- Loads the database and groups markers by `world`.
- Detects the current world on a 1 s `LoopAsync` + `ExecuteInGameThread` loop:
  `PlayerController:GetWorld():GetFullName()` → path → `db.worlds[path]` alias.
- **PlayerController:** cached. It comes from `RegisterInitGameStatePostHook` +
  `GameplayStatics:GetPlayerController(gs, 0)`. `FindFirstOf` is a fallback at most every 60 s.
- **Save read timing** (see ENGINE notes §7):
  - `SCAN_AFTER = 9` s after entering a world, plus 3 s with no load/save context.
  - Then `FindAllOf("SBSaveGame")` → `tracker.scanList`.
  - Queued into the safe tick via `shared.pendingJob` when a tick hook exists.
  - Armed once per load; re-armed after passing through the Lobby.
- Starting 3 s after entering a world, every second: `ui.attach(p)` and `mappins.attach(p)`. These
  register the tick hooks once.
- Keys:
  - **F6** toggles `shared.enabled`, which hides the compass and the map pins.
  - **F7** appends the player position, zone and world to `out/positions.txt`.
- **Dev channel**, active only if `out/dev.txt` exists: every second, if `out/cmd.lua` exists, it
  is loaded, deleted, and run in the game thread with this env:
  `{writeFile, log, db, tracker, ui, shared, current, scriptDir, outDir, getPc, out(...)}` plus
  globals. `out()` lines and errors go to `out/cmd_result.txt`, ending with `-- fim (Ns)`.
- `markerName(m)`: the first not-yet-owned item name, plus `(+N)`. It must become
  category-aware (HANDOFF step 3).

## tracker.lua

- State:
  - `obtained[itemAlias]`;
  - `opened[envId]`;
  - `envState[envId]`;
  - marker positions from the save (`fromSave`).
- **Save scan** (`scanList` → `scanOne`):
  - achievements `Acquire_Item_*` → items;
  - inventory items;
  - `DataMap_SBEnv` entries for marker envs: state, `bDropedReward` → opened, and
    `ActorLocation` → position (unless state `Off`).
- **Live hooks:**
  - `ServerRequest_ItemBucketItemAdd` → `markItem`;
  - `ServerRequest_ZoneEnvChangeState` → `setEnvState`, plus opened if the tag contains
    open/complete.
- **Persistence:** `out/collected.txt` lines `I <item>`, `E <env>`, `S <env> <state>`,
  `P <env> x y z`. Written every 5 s if dirty, and after scans. Loaded at start.
- `isDone(m)`: opened, or all items (or their equip alias) owned.
- `isOff(m)`: `envState == "Off"`.
- `contextSaves()`: the cheap check of the PC's load/save context pointers.

## ui.lua (compass)

- Finds the HUD (`WB_MainHUD_Master_C`) with `GetAllWidgetsOfClass`, caches it, and re-finds it
  at most every 10 s if it is gone.
- Builds once: a full-screen CanvasPanel at ZOrder 1000, a background bar 560×20 at y = 92, a center
  tick, 4 pins (the first is bigger), a label, and a header. All sizes are scaled by `K`.
- `update()`, per tick at 33 ms:
  1. filter not-done and not-blocked markers with a position;
  2. sort by distance;
  3. compute each marker's angle relative to the camera yaw;
  4. map ±90° onto the bar (clamped, with `<`/`>` at the edges);
  5. set the label for the nearest marker;
  6. set the header `"Roupas aqui: N (+M indisponíveis)"`.
- Tick attachment: the first loadable candidate among pawn `ReceiveTick`, PC `ReceiveTick`,
  CameraManager `ReceiveTick` and HUD `Tick`. One hook per function address. A
  `triedPath` cache avoids slow `StaticFindObject` misses.
- The floating label/diamond over the box in the 3D world **was removed** at the user's request.

## mappins.lua (world map)

- `attach(p)`: once the game menu (`WB_GameMenu_Master_C`) is on screen, registers the map Tick
  hook through a `_G` indirection that allows hot reload.
- `update(map)`, inside the map Tick:
  - build or reuse an Overlay inside the icon container. Identity is checked by **address**. A
    rebuild guard disables the pins after 5 rebuilds in 10 s.
  - every 0.2 s, recompute the list. Each visible marker gets a pink diamond (`Image`, 36 px,
    45°) and a white label (`TextBlock`, 26 pt, shadow).
  - between full updates, only the scale is updated (`1/CurrentSize`) during the zoom animation.
- `volumeFor(alias)`: the `SBWorldMapVolume` whose `MapAlias` matches. Cached per world+alias.
- Placement formula and container details: see MAP-WIDGET.

## Files the mod writes (in `Mods/OutfitPins/out/`)

| File | Content |
|---|---|
| `collected.txt` | Persisted progress (the user's; never commit) |
| `positions.txt` | F7 dumps |
| `cmd.lua` / `cmd_result.txt` / `cmd_ready.txt` | Dev channel |
| `tbl_*`, `rows_*`, `harvest_*`, `names*.tsv` | Data dumps from dev commands |
