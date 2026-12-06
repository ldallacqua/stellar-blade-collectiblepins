# Architecture of the mod

```
main.lua ── dofile ──► collect_db.lua (fallback: outfit_db.lua)   markers per world
   │                    labels.lua     names and colours per category
   │                    icons.lua      the game's own icon texture per category
   │                    tracker.lua    collected state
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
- Detects the current world on a 1 s `LoopAsync` + `ExecuteInGameThread` loop:
  `PlayerController:GetWorld():GetFullName()` → path → `db.worlds[path]` alias.
- **PlayerController:** cached. It comes from `RegisterInitGameStatePostHook` +
  `GameplayStatics:GetPlayerController(gs, 0)`. `FindFirstOf` is a fallback at most every 60 s.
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
- Starting 3 s after entering a world, every second: `ui.attach(p)` and `mappins.attach(p)`. These
  register the tick hooks once.
- Keys:
  - **F6** toggles `shared.enabled`, which hides the compass and the map pins.
  - **F7** appends the player position, zone and world to `out/positions.txt`.
- **Dev channel**, active only if `out/dev.txt` exists: every second, if `out/cmd.lua` exists, it
  is loaded, deleted, and run in the game thread with this env:
  `{writeFile, log, db, tracker, ui, shared, current, scriptDir, outDir, getPc, out(...)}` plus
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
- **Live hooks:**
  - `ServerRequest_ItemBucketItemAdd` → `markItem`. If the item is a loose pickup within 15 m of
    the player, that marker is opened too.
  - `ServerRequest_ZoneEnvChangeState` → `envChanged`:
    - sets the state and clears `disabled`;
    - entering one of `m.states`, or a state containing open/complete, opens the marker and
      completes its record achievements.
- **Persistence:** `out/collected.txt`. Line types: `I <item>`, `A <achievement>`, `E <env>`,
  `S <env> <state>`, `D <env>`, `P <env> x y z`. The file is written every 5 s if dirty, and after
  scans. It is loaded at start. Old files (I/E/S/P only) still load.
- `isDone(m)` is true if any of these holds:
  1. all of the marker's records are read;
  2. the marker is opened;
  3. its state is in `m.states`;
  4. it has at least one unique item and all of them (or their equip alias) are owned.
- `isBlocked(m)` (alias `isOff`) is true if either holds:
  - the marker is disabled;
  - its state is `Off` and (`m.init ~= "Off"` or `m.reward`).
- `init(opts)`: index and load, with no hooks. The dev test uses it with `opts.file`.
  `install(opts)` = `init` + hooks + the persist loop.
- `contextSaves()`: the cheap check of the PC's load/save context pointers.

## savefile.lua

Reads `StellarBladeSave00.sav` from disk. It touches no game objects. Details and measurements:
ENGINE notes §7.

- `path()`: `%LOCALAPPDATA%\SB\Saved\SaveGames\` + SteamID64 from `steam_autocloud.vdf`. Never
  log the path.
- `probe(p)`: size and the last 256 KB, with the file open for about 0.3 ms.
- `parse(d, yield)`: plain `string.find` for 8 exact Name+Type pairs, events sorted by position,
  same state machine as `tools/debug/savestate.js`. Keep the two in sync. Calls `yield` between
  steps. Returns `{ items, ach, env, stats }`.
- `valid(d, facts)`: a `GVAS` header, > 100 achievements and > 100 env entries.
- `watcher(opts)`: `tick()` does one step. Every 5 s it probes. When the size or tail has
  changed and then stays the same for one more probe, it reads the file, and the parse runs as a
  coroutine, one step per tick. Then `opts.apply(facts)`. `poke()` probes on the next tick.
  `ok()` is true once a save was parsed.
- Tested by `devcmds/test_savefile.lua`.

## icons.lua

The game's own icons, per category (user decision, 2026-12-06: "use os icones do proprio game
primeiro"). Only textures that stay loaded in a world (ENGINE notes §8).

- `BY_CAT`: outfit = `Album/Icons/Icon_Character`; can, exospine, gear, cores = `Item/Scan/scan_*`;
  memory, document, passcode = `Album/Icons/*`; box = `Map/Pin/Icon_Pin_Box`, chest =
  `Map/Pin/Icon_Pin_Puzzle`. `TILE` = `HUD/WhiteRoundBox` (the backing).
- `ready()`: looks up a sentinel (`scan_can`) once. If it is there, it resolves all paths and logs
  `ícones do jogo: ligados`. If not, no icons, and it retries after 60 s, at most 3 times per
  session, because each `StaticFindObject` miss freezes the game ~0.4 s. Every path is looked up
  only once.
- `texture(cat)`, `tile()`, `tint(cat, color)`. Box and chest are `NATIVE` (white tint, since
  the pin textures are already blue).
- Call only inside a Tick.

## ui.lua (compass)

- Finds the HUD (`WB_MainHUD_Master_C`) with `GetAllWidgetsOfClass`, caches it, and re-finds it
  at most every 10 s if it is gone.
- Builds once: a full-screen CanvasPanel at ZOrder 1000, a background bar 560×20 at y = 92, a center
  tick, 4 pins (the first is bigger: 26 vs 19), a label, and a header. All sizes are scaled by
  `K`. Each pin is a dark backing plus an icon; pin 1 is added last, so it is on top.
- `update()`, per tick at 33 ms:
  1. filter not-done and not-blocked markers with a position;
  2. sort by distance;
  3. compute each marker's angle relative to the camera yaw;
  4. map ±90° onto the bar (clamped, with `<`/`>` at the edges);
  5. set the label for the nearest marker;
  6. set the header `"Colecionáveis aqui: N  (+M indisponíveis)"`.
- Each pin takes its marker's category icon and colour (`icons.texture(cat)`,
  `icons.tint(cat, color)`). It calls the game only when that pin's category changes. Without
  the game icons, a coloured square.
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
    - each visible marker gets a dark backing + the game's icon (54 px) in its category colour,
      and a white label (`TextBlock`, 26 pt, shadow). Without the game icons: a diamond (36 px,
      45°);
    - boxes and chests are smaller (`SMALL_ICON`: ×0.75 / ×0.85) and never get a label;
    - labels show only when `CurrentSize >= LABEL_ZOOM` (1.4): zoom levels 1.5 and 2.5, not 1;
    - colour, scale and visibility are set only when they change.
  - Between full updates, only the scale and label visibility change, during the zoom
    animation.
  - **Legend:** a title `"Faltam aqui: N  (+M indisponíveis)"` and one row (icon + `"<word>  N"`)
    per category present on the page, in `CAT_ORDER`.
    - It is added to `map.WidgetTree.RootWidget`, only if that is a `CanvasPanel`, so it stays
      fixed on screen. Otherwise the legend is skipped and logged.
    - Position: `LEGEND_X/Y` = (110, 530) in 4K units, top-left, below the area name. Checked
      with screenshots.
    - It is built once per map widget, lazily, inside the Tick.
- `volumeFor(alias)`: the `SBWorldMapVolume` whose `MapAlias` matches. Cached per world+alias.
- Placement formula and container details: see MAP-WIDGET.

## Files the mod writes (in `Mods/OutfitPins/out/`)

| File | Content |
|---|---|
| `collected.txt` | Persisted progress (the user's; never commit) |
| `positions.txt` | F7 dumps |
| `cmd.lua` / `cmd_result.txt` / `cmd_ready.txt` | Dev channel |
| `tbl_*`, `rows_*`, `harvest_*`, `names*.tsv` | Data dumps from dev commands |
