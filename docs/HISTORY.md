# History: bugs, crashes and their root causes

In chronological order, from the first session (2026-12-05). Read this before changing similar code.

| # | Symptom | Root cause | Fix |
|---|---|---|---|
| 1 | Compass never appeared | `GetAllWidgetsOfClass` out items are `RemoteUnrealParam`; the code used them directly | `unwrap(v)` tries `v:get()` first |
| 2 | Collected boxes still shown | `SaveGameData` context pointers are null after loading, and the full save object is GC'd about 20 s after entering a world | One `FindAllOf("SBSaveGame")` in the right window, and persistence to `out/collected.txt` (states and positions included) |
| 3 | **Crash** 6 s after entering a map (`UE4SS.dll+0x9b8605`, read 0xffff…) | Save read too early, while the game was still building it | Read at ≥ 9 s plus 3 s without load/save context (about 12 s). A version at ≥ 15 s missed the save, which is gone at 22 s. |
| 4 | **Crash** after opening and closing the menu several times | Widget updates from `ExecuteInGameThread`, which runs inside arbitrary `ProcessEvent`. The dump showed `UCanvasPanelSlot::execSetPosition`. | All widget work moved into the player character's BP `ReceiveTick` hook; the save read is queued into it |
| 5 | **Crash** on load (`UE4SS.dll+0xd57188`, read 0xf) | A dev probe called `LoadAsset` while the user was loading a save | Never `LoadAsset` during loads |
| 6 | **Crash** with the map open (`UE4SS.dll+0x9d524f`, read 0x18) | A dev probe read generic property values of many types, plus `GetAllWidgetsOfClass(TopLevelOnly=false)` | Read only safe scalar types and known structs |
| 7 | 380 ms freeze from a probe | `StaticFindObject` on a wrong path | Cache failed paths (`triedPath`); look up the map tick only once the menu is open |
| 8 | Strong periodic stutter | A background watcher script polling too often | Keep watchers light |
| 9 | Floating label "too much in the face" | User feedback | Removed the 3D floating label |
| 10 | Map labels overlapped the diamonds | Labels were centered and offset by `GetDesiredSize`, which returned 0 | Left-aligned labels at `halfW + tx + offset`, pivot (0, 0.5) |
| 11 | **29,000 widgets leaked** on the map (FPS 144 → 33) | `c.map == map` compared two different Lua wrappers of the same UObject, which is always false, so the overlay was rebuilt every frame | Compare `GetAddress()`. Added a rebuild guard. Removed the leaked widgets live with `RemoveChildAt` from the end. |
| 12 | Save parser attributed states to the wrong object | In the GVAS file `EnvStateSlotTag` comes **before** `EnvAlias` | `savescan.js` keeps the pending state until the alias appears |
| 13 | Map error `mappins.lua:51 ... UObject instance is nullptr` in `AddChildToOverlay` (caught, no crash) | The map Tick ran while `Overlay_Active` or its parent did not exist (menu opening/closing) | `iconHost()` checks both with `IsValid()`. If one is missing, nothing is built and the rebuild guard is not counted; it retries next tick. |
| 14 | Save read at 22 s found only the stub | The game saves right after arriving; the context was busy until ~19 s, then the 3 s idle wait | Each later save re-arms the read until a full one succeeds; context timings logged (ENGINE §7) |
| 15 | (Caught before shipping) Every NieR can would have shown as collected | The builder counted `On` as picked, but `Env_Can_Nier` **starts** `On` | Only `GetCan` counts. The builder sanity check is that no marker counts its own `init` state as done. |
| 16 | In-memory save read found only the stub after Continue, and missed the short phone-call autosave | The full `SBSaveGame` object is gone or never kept; saves can be shorter than the 1 s context polling | The mod reads the save **file** on disk (`savefile.lua`): probe of size + last 256 KB every 5 s, full read and stepwise parse only after a change. The memory read is only a fallback (ENGINE §7) |
| 17 | `save no disco: erro ao ler (... has no instance inside lua_instances unordered map)` after each save read (caught; facts were applied) | The watcher logged and applied from inside its own coroutine; UE4SS functions such as `print` fail there | Only parsing runs in the coroutine; validating, logging and applying run in `tick()` after it ends. The dev test now logs through the real `print` |
| 18 | The 4 Christmas drone presents in Xion showed as unavailable | `reward = true` hid every reward switch while `Off`, but these are `Off` only until you get close | Switches started by a level sequence (`E_Seq_*`) are not `reward`; their reward tags count as done. The Santa Dress box also got its missing reward (`REWARD_OVERRIDE`) |

| 19 | A picked document ("Foguete para a Colônia") stayed on the compass and the map | The live hooks (`ServerRequest_ZoneEnvChangeState`, `ServerRequest_ItemBucketItemAdd`) never fire; only the next save showed the pickup | `live.lua` reads `SBZoneEnvActor.StateTagName` of nearby markers 10×/s; a change near the player marks the marker until the save confirms |
| 20 | **Crash** on the first hover over a game icon on the map, during an investigation | A dev spy had native hooks on `PlaySound2D`, `SpawnSound2D`, `UserWidget:PlaySound`, `AudioComponent:Play/SetSound` | Removed; ENGINE notes §2: never hook native engine sound functions. Blueprint hooks on the map were fine |

Open: ~1 s hitch when closing menus (HANDOFF §4).
