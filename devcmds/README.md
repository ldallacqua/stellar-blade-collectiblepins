# devcmds: Lua run inside the game through the dev channel

How to run one: copy it to `<game>\...\ue4ss\Mods\OutfitPins\out\cmd.lua` while
`out\dev.txt` exists. The result appears in `out\cmd_result.txt`. See `docs/DEV-WORKFLOW.md`.

Every command runs inside `ExecuteInGameThread`. **Never modify widgets from a command.**

| File | What it does | Safety |
|---|---|---|
| `dump_album.lua` | Dumps AlbumTable + AchievementTable (columns + row names). **Template for safe table dumps** (no LoadAsset). | Safe, ~2 s freeze |
| `dump_reward_sources.lua` | Exports the selected spawn, character and spawn-group columns to `out/tbl_*.tsv` in small steps | Read-only; uses loaded tables in a stable world |
| `dump_tables.lua` | Dumps the main tables | Has a `LoadAsset` fallback: use only in a world, idle, or remove the fallback |
| `dump_more.lua` | More tables (quests, gifts, achievement…) | **Has LoadAsset**; never run while loading. Probably the probe that crashed once. |
| `names.lua`, `names2.lua` | Item names from ItemStringTable, current language + English | Safe |
| `names_collect.lua` | Names for `data/name_keys.tsv` (records + items) → `out/names_collect.tsv`. Needs `out/name_keys.tsv`. Skips string tables that are not in memory | Safe (in a world) |
| `probe_savemgr.lua` | Lists `GameInstance.SaveObjectManager.SaveObjectList`. It was empty when idle (2026-12-06) | Safe; aborts during load/save |
| `probe_enum.lua` | Numeric values of `ESBObjectState` (None 0, Enable 1, Disable 2) | Safe |
| `test_labels.lua` | Pure-Lua test of `labels.lua`: a name for every marker, no tag or passcode leaks → `out\test\labels.tsv` | Safe |
| `probe_icons.lua` | One `FindAllOf("Texture2D")` (~0.5 s freeze): which of the game's icon textures are loaded → `out\textures_ui.txt` | Stable world only, not while loading |
| `preview_icons.lua` | Shows candidate icon textures on the HUD (white and tinted) for a screenshot; run again to remove. Widgets are built in the compass tick (`shared.pendingJob`) | Safe; set `_G.OUTFITPINS_PREVIEW_LIST` for another list |
| `hotload_mappins.lua` | Hot-loads `mappins.lua` + `icons.lua` from `out\test\` (swaps `_G.OUTFITPINS_MAP_TICK`; old widgets are removed by name) | Safe; the compass needs a restart |
| `spy_rpcs.lua` | Hooks the PlayerController's env/achievement/item RPCs and logs their arguments to `outspy.txt`; run again to remove. **They never fired** (2026-12-06), even when picking up a document | Safe (registering was fine) |
| `probe_envactors.lua` | `GetAllActorsOfClass(SBZoneEnvActor)` + `EnvSpawnAlias`/`StateTagName` of the current world's markers → `outenvactors.txt`. 180 actors in Xion, < 1 ms | Safe (in a world) |
| `trace_pickups.lua` | Records observed `StateTagName` / `IsValid` changes for Fada, gear box 048, puzzle chest 132, and every Xion supply box → `out/pickup_trace_*.tsv`. Stops in six minutes or on a second run | Read-only; start idle in Xion |
| `probe_map_hover.lua` | One-shot on the next map Tick: map/pointer/icon function and property names (filtered), widget tree, sound properties → `outmap_hover.txt` | Safe (names and a few typed reads only) |
| `spy_mapsound.lua` | Hooks the map BP's `IconHover`/`IconUnHover`/... and logs pointer position, pan, zoom → `outspy_sound.txt` | Safe now. **An earlier version with native hooks on engine sound functions CRASHED the game** |
| `probe_sounds.lua` | Lists loaded UI sound assets (`FindAllOf` SoundCue/SoundWave) → `outsounds_ui.txt` | ~1 s freeze; stable world only. Not run yet |
| `test_savefile.lua` | Pure-Lua test of `savefile.lua` on a copy of the save in `out\test\copy.sav`: same lines as `savestate.js` → `out\test\savefile_state.txt`, then watcher + `tracker.applySave` counts per world. Never prints the save path | Safe |
| `test_lifecycle.lua` | Pure-Lua test of the world-transition lifecycle: loads `out\test\main.lua`, `icons.lua` and `mappins.lua` in a sandbox where every UE4SS function is a fake and other globals (including `_G`) are blocked. It simulates LoadMap/InitGameState, the viewport world and its clock. 38 checks passed on 2026-12-06 | Safe (no game object, no hook) |
| `test_tracker.lua` | Pure-Lua test of `tracker.lua` + `collect_db.lua` loaded from `out\test\`, with a state file. No hooks, no game objects | Safe |
| `probe_text.lua` | Text and string-table experiments | Safe |
| `probe_save.lua` | Reads the in-memory save step by step, logging each step to `out/probe.txt` first | Only in the save window (~9–20 s after entering a world) |
| `probe_ctx.lua`, `probe_all.lua`, `probe_mgr.lua` | Save-context / manager probes | Mostly safe; `probe_all` uses FindAllOf (~0.4 s) |
| `diag2.lua`, `diag_ingame.lua` | Status: world, zone, markers with done/blocked/distance | Safe |
| `timing.lua` | Measures the cost of the calls the mod makes repeatedly | Safe |
| `probe_tick.lua` | Lists per-frame BP events on the HUD | **Has LoadAsset** |
| `hud_test.lua`, `umg_test.lua` | Early widget experiments | **Touch widgets from ExecuteInGameThread → can crash.** Reference only. |
| `probe_map.lua`, `probe_map2.lua` | First map explorations | Reference |
| `probe_map3.lua` | Generic property dump of the map widget | **CRASHED the game** (generic property reads). Do not run. |
| `probe_map4.lua` | Map widget tree with safe reads only | Safe (menu → map open) |
| `probe_map5.lua` | Map volumes + pan/zoom state + container transforms | Safe (map open); uses FindAllOf once |
| `probe_map6.lua` | StaticFindObject experiment | Cost 378 ms (missing path); reference |
| `clean_map_overlays.lua` | Removes leaked `OutfitPins*` overlays from the map icon container, from the end, in batches | Safe (map open) |
