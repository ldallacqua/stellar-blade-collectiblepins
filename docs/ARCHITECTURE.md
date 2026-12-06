# Architecture of the mod

```
main.lua ── dofile ──► collect_db.lua (fallback: outfit_db.lua)   markers per world
   │                    labels.lua     names and colours per category
   │                    icons.lua      the game's own icon texture per category
   │                    tracker.lua    collected state
   │                    live.lua       live state of nearby objects → tracker.liveChange
   │                    savefile.lua   reads the save file on disk → tracker.applySave
   │                    ui.lua         compass (HUD)
   │                    mappins.lua    map pins
   └── shared table: { enabled, maxShown, log, name(m), category(m), word(cat), color(cat),
                       isDone(m), isBlocked(m), currentMarkers(), worldPath(), getPc(), ktl,
                       pendingJob }
```

## main.lua

- Loads `collect_db.lua`. If that fails, it loads `outfit_db.lua` so the mod keeps working, and
  logs it. The `carregado:` line names the database used. Markers are grouped by `world`.
- Detects the current world on a 1 s `LoopAsync` + `ExecuteInGameThread` loop from
  the engine viewport. The world's address distinguishes new instances of the same map.
  Its full name maps to a `db.worlds[path]` alias.
- **PlayerController:** gets a fresh reference with
  `GameplayStatics:GetPlayerController(viewport, 0)`. The engine instance is process-wide;
  the viewport, world and controller references are read as needed.
- **Save file** (main source of collected state, since 2026-12-06): `savefile.watcher` driven by
  a `LoopAsync(500)`. One step per call: a probe every 5 s, or the next step of a parse in
  progress. Results go to `tracker.applySave` and the log line `save no disco: +N novos [...]`.
  When a save/load context ends, `saveWatch.poke()` probes at once.
- **In-memory save read**: only while the file has not been read (`saveWatch.ok()` is false),
  e.g. when the file is not found. Its timing (see ENGINE notes §7):
  - `SCAN_AFTER = 9` s after entering a world, plus `IDLE_BEFORE_READ = 3` s with no load/save
    context.
  - Then `FindAllOf("SBSaveGame")` → `tracker.scanList`.
  - Queued into the safe tick via `shared.pendingJob` when a tick hook exists. `readSaves`
    checks the contexts again before reading.
  - Armed once per load; re-armed after passing through the Lobby.
  - Until a full save has been read since the Lobby, each save/load context that ends re-arms
    the read.
  - Context transitions are logged: `save: jogo carregando/gravando (N s no mapa)` and
    `save: jogo livre (N s no mapa, ocupado por M s)`.
- **Live detection** (since 2026-12-06): `live.tick(pc, worldAlias)` runs every 0.1 s from the
  compass Tick hook (`shared.gameTick`, called by `ui.lua` after its update). While that tick is
  stopped (game paused in a menu or reading a document), a `LoopAsync(250)` queues one
  `ExecuteInGameThread` at most once per second, always with the same pre-created function:
  this UE4SS never releases the function passed to it (ENGINE §11), and it must never be called
  from inside the game thread (ENGINE §1). The observer, F7 and the dev channel follow the same
  rule.
- Starting 8 s after entering a world, with a pawn and inactive load/save contexts, the
  world observer enables live reads and calls `ui.attach(p)` and `mappins.attach(p)`.
  LoadMap pre suspends engine-facing work and clears actor and widget references. Queued
  live reads recheck the world address and load/save contexts before using the actor
  index. The transition ends only when the viewport world's own clock has advanced 2 s
  (this UE4SS never delivers our LoadMap post; HANDOFF, "World transition incident").
- Keys:
  - **F6** toggles `shared.enabled`, which hides the compass and the map pins.
  - **F7** appends the player position, zone and world to `out/positions.txt`.
- **Dev channel**, active only if `out/dev.txt` exists: every second, if `out/cmd.lua` exists, it
  is loaded, deleted, and run in the game thread with this env:
  `{writeFile, log, db, tracker, ui, live, shared, current, scriptDir, outDir, getPc, out(...)}` plus
  globals. `out()` lines and errors go to `out/cmd_result.txt`, ending with `-- fim (Ns)`.
- `shared.name(m)` = `labels.name(m, tracker)`.

## labels.lua

- `CATS[cat] = { word, color }` for the 14 categories (PT-BR word, RGB 0–1). `category(m)`
  returns `"outfit"` for old `outfit_db` markers, which have no `cat`.
- `name(m, tracker)`:
  - Records: `"Pen drive: <title>"` / `"Documento: <title>"`, showing the first unread record
    plus `(+N)` for the others.
    - **Passcodes show only `"Senha"`.** The record title is the code itself, and showing it
      would give the code away before the corpse is found.
    - A corpse with a passcode and a memory stick: `"Senha + Pen drive: <title>"`.
  - NieR cans: `"Lata NieR"`. Boxes and chests: the category word.
  - Item-based markers: the first unique item not yet owned, plus `(+N)`.
    - `"Padrão de Design: "` is stripped.
    - Cans get `"Lata: "`.
    - If there is no name, the category word is used.
- Tested with `devcmds/test_labels.lua`: every marker has a name, and no tag or passcode leaks.

## tracker.lua

The rules are documented at the top of the file. `tools/analysis/donecheck.js` implements the same
rules in Node for offline checks; keep the two in sync.

- State, keyed by marker id:
  - `obtained[itemAlias]`;
  - `achDone[achievement]`, only achievements some marker uses;
  - `opened[id]`;
  - `envState[id]`;
  - `disabled[id]`, from the save's `EnvActivate == 2` (Disable);
  - marker positions from the save (`fromSave`).
- Indexes:
  - `byName`: every name of an object (`m.id` plus `m.names`) → markers;
  - `wantAch`: achievement → markers;
  - `pickupBy`: loose-pickup item → markers.
- **Save scan** (`scanList` → `scanOne`):
  - achievements: `Acquire_Item_*` → items, unless `bCompleted == false`;
    `Ach_Album_Unlock_*` with `bCompleted` → `achDone`;
  - inventory items;
  - `DataMap_SBEnv` entries of marker objects:
    - state;
    - `bDropedReward` → opened;
    - `EnvActivate` (enum byte; 2 = Disable) → disabled;
    - `ActorLocation` → position, unless the state is `Off`.
- **Save file facts** (`applySave(facts)`, from `savefile.lua`): the same rules as `scanOne`.
  Items, records and opened objects are only added, so something picked up live and not yet
  saved stays. State, disabled and position follow the save. Returns the number of new facts and
  a report.
- **Live changes** (`liveChange(name, old, new, dist)`, called by `live.lua`):
  - sets the state and clears `disabled`;
  - entering one of `m.states`, or a state containing open/complete, opens the marker and
    completes its record achievements (persisted);
  - any other change of a document, memory, passcode or can within `LIVE_RADIUS` (10 m) of the
    player marks it **live-done for this session only** (`liveDone`, not written to the file).
    The save confirms it when the game writes; if the game closes first, the item is back, as in
    the game.
- **Live hooks** `ServerRequest_ItemBucketItemAdd` → `markItem` and
  `ServerRequest_ZoneEnvChangeState` → `envChanged` are still registered, but **they never
  fire** (spy, 2026-12-06). Do not rely on them.
- **Persistence:** `out/collected.txt`. Line types: `I <item>`, `A <achievement>`, `E <env>`,
  `S <env> <state>`, `D <env>`, `P <env> x y z`. The file is written every 5 s if dirty, and after
  scans. Older files still load their collection facts. Only `V 2` caches supply positions,
  because older versions could associate a position with the following object.
- `isDone(m)` is true if any of these holds:
  0. it is live-done this session;
  1. all of the marker's records are read;
  2. the marker is opened;
  3. its state is in `m.states`;
  4. it has at least one unique item and all of them (or their equip alias) are owned;
  5. `m.ach` (the achievement that marks it done: `Kill_Character_*` of a boss the save does not
     keep, `PhotoChallenge_*_<n>`) is complete.
  Save facts also open markers: an enemy spawn of `m.npcs` with `LifeState` 5, and a `pickup`
  marker whose spawn point has `bGetStorage` (both persisted as `E <marker>`). An enemy marker with
  no position in the tables (AbyssLab, Beach) takes the spawn's `ActorLocation` from the save.
- `isBlocked(m)` (alias `isOff`) is true if either holds:
  - the marker is disabled;
  - its state is `Off` and (`m.init ~= "Off"` or `m.reward`);
  - `m.need` is not complete (a photo challenge whose request was not accepted).
  Paired vending cans use machine coordinates and remain available while the dispensed
  actor is disabled. The acquisition alias still drives completion.
- `init(opts)`: index and load, with no hooks. The dev test uses it with `opts.file`.
  `install(opts)` = `init` + hooks + the persist loop.
- `contextSaves()`: the cheap check of the PC's load/save context pointers.

## savefile.lua

Reads `StellarBladeSave00.sav` from disk. It touches no game objects. Details and measurements:
ENGINE notes §7.

- `path()`: `%LOCALAPPDATA%\SB\Saved\SaveGames\` + SteamID64 from `steam_autocloud.vdf`. Never
  log the path.
- `probe(p)`: size and the last 256 KB, with the file open for about 0.3 ms.
- `parse(d, yield)`: plain `string.find` for 12 exact Name+Type pairs, events sorted by position,
  same state machine as `tools/debug/savestate.js`. Keep the two in sync. Calls `yield` between
  steps. Returns `{ items, ach, env, npc, got, stats }`: `ach` has every completed achievement
  except `Acquire_Item_*` (those are `items`); `npc[EventSpawnId] = { life, loc }`; `got[spawn point]`
  for picked loose items.
- `valid(d, facts)`: a `GVAS` header, > 100 achievements and > 100 env entries.
- `watcher(opts)`: `tick()` does one step. Every 5 s it probes. When the size or tail has
  changed and then stays the same for one more probe, it reads the file, and the parse runs as a
  coroutine, one step per tick. Then `opts.apply(facts)`. `poke()` probes on the next tick.
  `ok()` is true once a save was parsed.
- Tested by `devcmds/test_savefile.lua` and, with the tracker, by `devcmds/test_enemies.lua`.

## live.lua

Notices pickups at once by reading the state of nearby objects (user report, 2026-12-06: a picked
document stayed on the compass and the map until the next save).

- **No game object survives a tick** (HISTORY #23): the index keeps addresses only. Every pass
  (`ENV_EVERY`, 0.5 s) asks `GetAllActorsOfClass(SBZoneEnvActor)` again (~0.3 ms + ~4 µs per
  actor; 308 in Terras Áridas) into one reused out table (ENGINE §11), and reads objects from
  that list, checking the alias before reading a state (addresses can be reused after GC).
- Every `REINDEX_EVERY` (5) s the address list is refreshed, and only addresses that were not in
  the previous list are read: `INDEX_PER_PASS` (30) per pass, `EnvSpawnAlias`, keeping the actors
  that are markers (`tracker.markersFor`). Every `FULL_REINDEX_EVERY` (60) s all are read again,
  since another actor can take an address between two lists. Each list costs ~160 KB of Lua
  garbage with 308 actors (ENGINE §11), so far from every open marker the list is asked only at
  the reindex; within 40 m of one, every pass. Baseline state: the last state seen, else the
  save's state (`tracker.envStateOf`; an object can stream in already opened), else the current
  `StateTagName`.
- Every pass: for each indexed marker that is not done and whose actor is within `WATCH_RADIUS`
  (40 m, using its world position at reindex), read `StateTagName`. A change → `tracker.liveChange` and a log line
  `objeto mudou (ao vivo): <alias> <old> -> <new> (N m)`.
- An actor that becomes invalid within `GONE_RADIUS` (10 m) → `liveChange(alias, last, "Sumiu")`
  (a picked can disappears from the world). Farther away it just streamed out: the entry keeps
  its last state for when the actor comes back.
- Starts after the world observer in `main.lua` confirms an idle world. Remote parameters
  from actor enumeration are unwrapped in that call.
- For loose regular cans, index the loaded `BP_Item_Can_C` actors via `SBItem` once per second
  in worlds with regular cans. The actor's `Arguemnts` FName array gives the three-digit
  suffix of its `Can_*` alias. Within 5 m, an item that is hidden during its interaction
  timer marks that exact alias via `tracker.markLiveItem`. The tracker treats it as owned
  for this session, and persists it when the save confirms the item.
- Reads only. Logs `ao vivo: N marcadores com objeto carregado` when that number changes.
  `live.stats()` keeps the last and longest pass and the KB the GC freed inside the longest one.

## icons.lua

The game's own icons, per category (user decision, 2026-12-06: "use os icones do proprio game
primeiro"). **Only the icon, no backing** (user request the same day). Only textures that stay
loaded in a world (ENGINE notes §8).

- `BY_CAT`: a list per category, first available wins:
  - outfit, memory, document, passcode = `Album/Icons/*`;
  - can = `Item/Icon_Can_s`; exospine = `Equip/ExospineFocus` (hexagon); gear =
    `Equip/GearFocus` (pentagon); all cores = `WorkShop/DroneCore_Tree`;
  - box = `Map/Pin/Icon_Pin_Box`, chest = `Map/Pin/Icon_Pin_Puzzle`;
  - fallbacks: `Item/Scan/scan_*`, which have a baked opaque black square.
- `FIT`: how much of the texture square the drawing fills (larger side), measured on
  screenshots. `scale(cat)` = `VISIBLE` (0.68) / FIT, so every icon looks the same size.
- `ready()`: looks up a sentinel (`Icon_Document`) once. If it is there, icons are on and it logs
  `ícones do jogo: ligados` (plus any category without an icon or on a fallback). If not, no
  icons, and it retries after 60 s, at most 3 times per session, because each `StaticFindObject`
  miss freezes the game ~0.4 s. Every path is looked up only once.
- `texture(cat)`, `scale(cat)`, `tint(cat, color)`. The map-pin textures are `NATIVE` (white
  tint, since they are already blue).
- Call only inside a Tick.

## ui.lua (compass)

- Finds the HUD (`WB_MainHUD_Master_C`) with `GetAllWidgetsOfClass`, caches it, and re-finds it
  at most every 10 s if it is gone.
- Builds once (style from `docs/UI-REVIEW.md`): a full-screen CanvasPanel at ZOrder 1000; a
  460×84 blue-black plate (alpha 0.78) at y = 36 with a 96×2 cyan hairline and eight thin corner
  brackets; a 404×16 strip with seven static ticks (the center one taller, off-white); 4 pins
  (30 for the nearest, 22 for the others) on the strip; chevrons `‹ ›`; the name (left) and the
  distance (right) above the strip; the header and the unavailable count below it. Texts use the
  game's fonts (`/Game/Art/Font/Bold`, `Mideum`), Roboto if missing. All sizes are scaled by
  `K`. Pin 1 is added last, so it is on top.
- `update()`, per tick at 33 ms:
  1. filter not-done and not-blocked markers with a position;
  2. sort by distance;
  3. compute each marker's angle relative to the camera yaw;
  4. map ±90° onto the strip (clamped; a chevron shows on the side of an off-strip nearest item);
  5. set the name (clipped to 30 characters) and distance of the nearest marker; the distance
     turns amber under 25 m;
  6. set the header `"Faltam aqui: N"` and `"+M indisponíveis"` (only when M > 0);
  7. every 0.5 s, if the game's own track compass (`WB_MainHUD_Track_Set`) is visible, move the
     whole compass down 140 units so they do not overlap.
  Then it calls `shared.gameTick(now)` (the live pass).
- Each pin takes its marker's category icon, colour and size (`icons.texture/tint/scale`). It
  calls the game only when that pin's category changes. Without the game icons, a coloured
  square.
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
    - `iconHost(map)` first checks that `Overlay_Active` and its parent are valid. If not (the
      menu is opening or closing), nothing is built and the guard is not counted.
  - Every 0.2 s, recompute the list for this map page:
    - each visible marker gets the game's icon (base 54 px × `icons.scale(cat)`) in its
      category colour. Without the game icons: a diamond (36 px, 45°; boxes and chests smaller);
    - colour, scale and visibility are set only when they change.
  - Between full updates, only the scale changes, during the zoom animation.
  - **Name on hover only** (user request, 2026-12-06: too much text on screen): a tooltip like
    the game's own (a `Border`, blue-black at 0.85, with a `VerticalBox`: per item the name and
    the category word below in grey, items divided by a hairline, `(+N)` beyond four) in its own
    Overlay added after the pins, so it is on top. A name that starts with its category word
    (`Pen drive: ...`) loses the prefix; one equal to it shows one line. If the `Border` cannot
    be built, a plain `TextBlock` with a shadow is used. Every
    tick, `hover()` compares `map.PointerPosition` with each pin's translation in their shared
    coordinate space (MAP-WIDGET). The radius is `HOVER_SLACK` (1.25) × half the drawing,
    divided by the current zoom. The nearest pin gets the label; with several
    pins on the spot, up to `HOVER_MAX_NAMES` (4) items.
  - **Legend:** header `FALTAM AQUI` (cyan) with the total right-aligned, `+M indisponíveis`
    below when M > 0, a cyan hairline, then one row per category present on the page, in
    `CAT_ORDER`: icon (30), name, count right-aligned. Game fonts.
    - It is added to `map.WidgetTree.RootWidget`, only if that is a `CanvasPanel`, so it stays
      fixed on screen. Otherwise the legend is skipped and logged.
    - Position: a column from x = 313 to 752 (4K units), the span of the area title block,
      starting at y = 530 below it; rows 36 apart. Checked with screenshots.
    - It is built once per map widget, lazily, inside the Tick.
- `volumeFor(alias)`: the `SBWorldMapVolume` whose `MapAlias` matches. Cached per world+alias.
- Placement formula and container details: see MAP-WIDGET.

## Files the mod writes (in `Mods/CollectiblePins/out/`)

| File | Content |
|---|---|
| `collected.txt` | Persisted progress (the user's; never commit) |
| `positions.txt` | F7 dumps |
| `cmd.lua` / `cmd_result.txt` / `cmd_ready.txt` | Dev channel |
| `tbl_*`, `rows_*`, `harvest_*`, `names*.tsv` | Data dumps from dev commands |
