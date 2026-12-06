# devcmds: Lua run inside the game through the dev channel

How to run one: copy it to `<game>\...\ue4ss\Mods\CollectiblePins\out\cmd.lua` while
`out\dev.txt` exists. The result appears in `out\cmd_result.txt`. See `docs/DEV-WORKFLOW.md`.

Every command runs inside `ExecuteInGameThread`. **Never modify widgets from a command.**

| File | What it does | Safety |
|---|---|---|
| `dump_album.lua` | Dumps AlbumTable + AchievementTable (columns + row names). **Template for safe table dumps** (no LoadAsset). | Safe, ~2 s freeze |
| `dump_reward_sources.lua` | Exports the selected spawn, character and spawn-group columns to `out/tbl_*.tsv` in small steps | Read-only; uses loaded tables in a stable world |
| `dump_tables.lua` | Dumps the main tables | Has a `LoadAsset` fallback: use only in a world, idle, or remove the fallback |
| `dump_more.lua` | More tables (quests, gifts, achievement…) | **Has LoadAsset**; never run while loading. Probably the probe that crashed once. |
| `names.lua`, `names2.lua` | Item names from ItemStringTable, current language + English | Safe |
| `names_collect.lua` | Names for `data/name_keys.tsv` (records, items, enemies) in the game's language and in English → `out/names_collect.tsv` (key, text, English). Needs `out/name_keys.tsv`. Skips string tables that are not in memory | Safe (in a world); the culture switch is not saved |
| `culture.lua` | Switches the game's language in memory (not saved) and the mod's texts with it, for English screenshots on a PT-BR install; edit `WANT` (`en` / `pt-BR`) | Safe; menus opened afterwards use the new language |
| `probe_savemgr.lua` | Lists `GameInstance.SaveObjectManager.SaveObjectList`. It was empty when idle (2026-12-06) | Safe; aborts during load/save |
| `probe_enum.lua` | Numeric values of `ESBObjectState` (None 0, Enable 1, Disable 2) | Safe |
| `test_labels.lua` | Pure-Lua test of `labels.lua`: a name for every marker, no tag or passcode leaks → `out\test\labels.tsv` | Safe |
| `probe_icons.lua` | One `FindAllOf("Texture2D")` (~0.5 s freeze): which of the game's icon textures are loaded → `out\textures_ui.txt` | Stable world only, not while loading |
| `preview_icons.lua` | Shows candidate icon textures on the HUD (white and tinted) for a screenshot; run again to remove. Widgets are built in the compass tick (`shared.pendingJob`) | Safe; set `_G.COLLECTIBLEPINS_PREVIEW_LIST` for another list |
| `hotload_mappins.lua` | Hot-loads `mappins.lua` + `icons.lua` from `out\test\` (swaps `_G.COLLECTIBLEPINS_MAP_TICK`; old widgets are removed by name) | Safe; the compass needs a restart |
| `spy_rpcs.lua` | Hooks the PlayerController's env/achievement/item RPCs and logs their arguments to `outspy.txt`; run again to remove. **They never fired** (2026-12-06), even when picking up a document | Safe (registering was fine) |
| `probe_envactors.lua` | `GetAllActorsOfClass(SBZoneEnvActor)` + `EnvSpawnAlias`/`StateTagName` of the current world's markers → `outenvactors.txt`. 180 actors in Xion, < 1 ms | Safe (in a world) |
| `trace_pickups.lua` | Records observed `StateTagName` / `IsValid` changes for Fada, gear box 048, puzzle chest 132, and every Xion supply box → `out/pickup_trace_*.tsv`. Stops in six minutes or on a second run | Read-only; start idle in Xion |
| `probe_map_hover.lua` | One-shot on the next map Tick: map/pointer/icon function and property names (filtered), widget tree, sound properties → `outmap_hover.txt` | Safe (names and a few typed reads only) |
| `spy_mapsound.lua` | Hooks the map BP's `IconHover`/`IconUnHover`/... and logs pointer position, pan, zoom → `outspy_sound.txt` | Safe now. **An earlier version with native hooks on engine sound functions CRASHED the game** |
| `probe_sounds.lua` | Lists loaded UI sound assets (`FindAllOf` SoundCue/SoundWave) → `outsounds_ui.txt` | ~1 s freeze; stable world only. Not run yet |
| `test_savefile.lua` | Pure-Lua test of `savefile.lua` on a copy of the save in `out\test\copy.sav`: same lines as `savestate.js` → `out\test\savefile_state.txt`, then watcher + `tracker.applySave` counts per world. Never prints the save path | Safe |
| `test_lifecycle.lua` | Pure-Lua test of the world-transition lifecycle: loads `out\test\main.lua`, `icons.lua` and `mappins.lua` in a sandbox where every UE4SS function is a fake and other globals (including `_G`) are blocked. It simulates LoadMap/InitGameState, the viewport world and its clock. 43 checks passed on 2026-12-06, including the live pass driven by the compass tick with the once-per-second fallback | Safe (no game object, no hook) |
| `test_live.lua` | Pure-Lua test of `live.lua` from `out	est` against a copy of the previous version (`out	estlive_old.lua`) on the same fake world: same detections, and no actor object used after its tick (only addresses survive). Also: a marker that takes over a non-marker's address is read by the full reindex, and far from every marker the actor list is asked only at reindex. 9/9 on 2026-12-06 | Safe (no game object) |
| `test_outparam_leak.lua` | Measures the Lua memory kept per call for a new out table, a reused out table and a struct input param (`GetAllActorsOfClass`) | Safe (in a world); a few hundred calls |
| `heap_now.lua` | Live Lua heap after two full collections, and KB/s since the previous run | ~0.3 s freeze |
| `live_cost.lua` | Last and longest live pass, the KB the GC freed inside the longest one, peak heap at pass start, actor lists requested | Safe |
| `live_reset.lua` | Resets those maxima to start a measuring window | Safe |
| `probe_alloc.lua` | Lua KB allocated by one `GetAllActorsOfClass` with a reused table, by `:get()` on each item, and by an address map | Safe (in a world); stops the GC for a moment |
| `probe_hud_fonts.lua` | Lists every TextBlock of the HUD with its font object, typeface and size → `outhud_fonts.txt` (runs as `shared.pendingJob` in the compass tick) | Safe (in a world, HUD visible) |
| `probe_hud_compass.lua` | Ancestor chain of the game's own compass text (`Text_N`) with visibility and slot layout → `outhud_compass.txt` | Safe (in a world, HUD visible) |
| `probe_fonts.lua` | `FindAllOf` Font and FontFace: which font assets are loaded | ~0.9 s freeze; stable world only |
| `test_tracker.lua` | Pure-Lua test of `tracker.lua` + `collect_db.lua` loaded from `out\test\`, with a state file. No hooks, no game objects | Safe |
| `probe_text.lua` | Text and string-table experiments | Safe |
| `probe_save.lua` | Reads the in-memory save step by step, logging each step to `out/probe.txt` first | Only in the save window (~9–20 s after entering a world) |
| `probe_ctx.lua`, `probe_all.lua`, `probe_mgr.lua` | Save-context / manager probes | Mostly safe; `probe_all` uses FindAllOf (~0.4 s) |
| `diag2.lua`, `diag_ingame.lua` | Status: world, zone, markers with done/blocked/distance | Safe |
| `timing.lua` | Measures the cost of the calls the mod makes repeatedly | Safe |
| `probe_costs.lua` | Time and Lua garbage per call: property reads, UFunction calls, actor lists, a full GC (docs/PERFORMANCE.md) | Read-only; freezes the game ~1 s; stops the GC for a moment |
| `probe_rootloc.lua` | Checks `RootComponent.RelativeLocation` and `CameraCachePrivate.POV` against the UFunctions (same values), and times both | Read-only (in a world) |
| `probe_icon_cost.lua` | First and second `StaticFindObject` of every icon texture `icons.lua` uses | Read-only; the first run of a session freezes ~0.4 s |
| `probe_find_cost.lua` | First vs second `StaticFindObject` of UI textures the mod never uses, and `LoadAsset` of a loaded texture | **Has LoadAsset** (of an already loaded texture): stable world only, never while loading |
| `probe_can_icons.lua` | First `StaticFindObject` of the can-collection textures: none is loaded in the world (each miss ~230 ms) | Read-only; freezes ~1.6 s |
| `probe_clock.lua` | Resolution and cost of `os.clock` (1 ms steps, ~80 ns) and of a UFunction clock | Safe |
| `probe_tick.lua` | Lists per-frame BP events on the HUD | **Has LoadAsset** |
| `hud_test.lua`, `umg_test.lua` | Early widget experiments | **Touch widgets from ExecuteInGameThread → can crash.** Reference only. |
| `probe_map.lua`, `probe_map2.lua` | First map explorations | Reference |
| `probe_map3.lua` | Generic property dump of the map widget | **CRASHED the game** (generic property reads). Do not run. |
| `probe_map4.lua` | Map widget tree with safe reads only | Safe (menu → map open) |
| `probe_map5.lua` | Map volumes + pan/zoom state + container transforms | Safe (map open); uses FindAllOf once |
| `probe_map6.lua` | StaticFindObject experiment | Cost 378 ms (missing path); reference |
| `clean_map_overlays.lua` | Removes leaked `CollectiblePins*` overlays from the map icon container, from the end, in batches | Safe (map open) |
