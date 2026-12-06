# HANDOFF: exactly where work stopped

## Release v1.0.0 (2026-12-06, evening)

Done: the first public release, on GitHub and as a Nexus Mods draft.

| | State |
|---|---|
| Repository | Public. History rewritten so every commit uses the noreply address. MIT license. |
| GitHub release | [v1.0.0](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/tag/v1.0.0), built and attested by `release.yml` from tag `v1.0.0` (commit `1bbecd5`) |
| Archive | `CollectiblePins-1.0.0.zip`, SHA-256 `45f63fd7…9765c30`; a local `node tools/package.js` gives the same bytes |
| Nexus Mods | [mod 4280](https://www.nexusmods.com/stellarblade/mods/4280), **unpublished draft**. Same zip uploaded through the API with MD5. Description, gallery, UE4SS requirement set; virus scan "Safe to use" |
| Thumbnail | The user rejected the AI thumbnail (invented map and icons) and chose option 5 of 6 built from real captures: sunlit Eve, the map in a panel, the compass. On Nexus (old image deleted, "Media: AI-Generated" unticked) and as `thumbnail.jpg` in the `media` release |
| Waiting on the user | The OK to click Publish; the Permissions step (empty). No header banner (optional; Chrome blocks the site's crop dialog) |

How to cut the next release, the Nexus API steps and their pitfalls: docs/RELEASING.md. How the
thumbnail was made, and why not with an image model: RELEASING, "Thumbnail and screenshots".

What changed in the mod for 1.0.0:
- **English texts.** The game's culture is read once per world load
  (`KismetInternationalizationLibrary:GetCurrentCulture()`): `pt*` → Portuguese, anything else →
  English. `out/lang.txt` (`en`/`pt`) forces one.
  - Item, record and enemy names come from the game in both languages (`name_en`, `title_en`,
    `enemy_en` in `collect_db.lua`, collected by `devcmds/names_collect.lua`).
  - `devcmds/culture.lua` switches the game and the mod live, for tests and screenshots.
  - Verified in game: compass ("Document: The Xion #2 · d…", "Remaining: 140", "+15
    unavailable"), map legend, hover ("Racer's High / Outfit"), and back to Portuguese.
- The compass name is cut at 26 characters (`NAME_MAX`). At 30 it ran into the distance.
- `VERSION` in `main.lua`. The load line reads `v1.0.0 carregado: ...`.

### Check against Game8 before the release

Category counts for the three open worlds, Game8's interactive map vs ours (Game8 data stays in
the scratchpad):

| | Xion G8 / ours | Terras Áridas G8 / ours | Grande Deserto G8 / ours |
|---|---|---|---|
| Can (+ NieR "Stellar Tear") | 8 / 8 | 15+8 / 23 | 16+7 / 23 |
| Memory stick | 5 / 5 | 37 / 37 | 52 / 46 |
| Document | 30 / 30 | 11 / 13 | 18 / 19 |
| Outfit | 3 / 9 | 7 / 8 | 5 / 5 |
| Gear | 2 / 7 | 9 / 12 | 7 / 8 |
| Body / beta / weapon core | 1 / 0 / 0 vs 0 / 0 / 1 | 2 / 4 / 4 vs 3 / 4 / 4 | 3 / 3 / 3 vs 3 / 3 / 3 |
| Drone / tumbler module | – | 4 / 1 vs 5 / 1 | 4 / 1 vs 4 / 1 |
| Exospine | – | 2 / 3 | 2 / 2 |
| Passcode | 6 / 1 | 8 / 4 | 11 / 5 |

- Where ours is higher, the extra markers are boxes and chests whose best item is in that
  category. Game8 pins those as chests or not at all.
- Where Game8 is higher:
  - Memory sticks, the Xion body core: rewards of side missions with no fixed place.
  - Passcodes: Game8 also pins where each code is *used*.
- The position match of the same data is in "Comparison with Game8's map" below.

### What to test in game (v1.0.0)

1. **Install from the release zip**, as a player would:
   - Close the game and move the current `ue4ss\Mods\CollectiblePins\` aside, keeping `out\`.
   - Extract `CollectiblePins-1.0.0.zip` into `ue4ss\Mods\` and copy `out\` back.
   - Start. The log shows `[CollectiblePins] v1.0.0 carregado: ...` and `idioma: pt-BR -> pt`.
2. **Portuguese** (normal): compass and map as before.
3. **English**:
   - Create `out\lang.txt` with `en` and enter a world (Continue or fast travel).
   - The compass shows "Remaining: N", the legend "REMAINING" and English category words.
   - Hover shows English item names.
   - Delete the file to go back to Portuguese.
4. **Compass names**: long names end in "…" before the distance and never touch it.
5. **F6** hides and shows everything.

## Performance pass (2026-12-06, branch perf/measure-and-optimize)

Done and measured in game. The method, tools, every run and what made the difference are in
docs/PERFORMANCE.md. Standing still in Terras Áridas, frame cap 144 fps:

| | Before (B1) | Now (C8) |
|---|---|---|
| Compass per update | 1.75 ms, ~29 times/s | ~0.25 ms |
| Mod on the game thread | 57–61 ms/s (6%) | 7.5–9 ms/s (0.75–0.9%) |
| Lua garbage | ~840 KB/s | 210–240 KB/s |
| Frames with mod work vs without | — | 6.95 vs 6.94 ms on average |
| Map zoom | ~120 fps, 12–14 ms frames (C3) | 144 fps, max 5 ms |
| Entry hitches the mod causes | ~221 ms + ~460 ms compass build + ~80 ms first map build | 198 ms once per session (the can icon), 34 ms compass build, 49 ms first map build (game paused) |

- The icons and fonts are looked up in the loading screen, where it does not show (219 ms).
- The 2 h 50 min soak (C5) showed a flat heap (5–14 MB) and the same fps and p99 as at the start.
- The game crashed at the end of that soak, idle in the background ("GameThread timed out
  waiting for RenderThread"). The dump points to a GPU-side hang, not the mod (HISTORY #32).

Known remaining costs (PERFORMANCE.md):
- One ~14 ms frame a few seconds after each save write, from the collection that frees the 5 MB
  save string.
- The ~350–475 ms hitch on the first menu open, which is the game's own.
- FrameProbe's own heap grows. In C8, one full collection after ten minutes took it from 21 MB to
  7 MB: its collector barely runs, and ~12 KB/s is kept for a reason not yet found. It is a dev
  tool that does not ship; keep its runs short.

**What to test in game** (with `outperf.txt` deleted, as normal play):
1. Continue into a world. The only thing the mod adds is one short hitch about 6 s after the
   load, on the first entry of the session. A later entry (fast travel) should add nothing.
2. Walk, run and fight. The compass should feel exactly like the game without the mod.
3. Open the Map tab. The pins appear in about a tenth of a second. Zoom in and out: no fps drop.
4. To measure: create `outperf.txt` (any tag on the first line) and read the `desempenho`
   lines in `UE4SS.log` (docs/PERFORMANCE.md).

Last updated: 2026-12-06 (afternoon, autonomous while the user was away). Active branch:
`feat/all-collectibles`, pushed. The map and the compass now also show what enemies drop
(Tumblers, treasure drones, bosses and elites with weapon cores), the 15 drone modules lying on the
ground, and the 31 photo challenges. All three are read from the save and passed in game and in
`devcmds/test_enemies.lua`. A comparison with Game8's interactive map found nothing collectible
left to add (section "Enemy drops, ground modules and photo challenges").

Before that, on the night of 2026-12-06: the world-transition fix passed in game, the `live.lua`
crash on the walk back to Xion was fixed, two UE4SS memory leaks were fixed, and the compass,
legend and hover label were restyled (`docs/UI-REVIEW.md`).

## Read this first when resuming

1. **Check the enemy, ground-module and photo pins in game** with the checklist in section
   "Enemy drops, ground modules and photo challenges". Kill a Tumbler or a treasure drone and
   check that its pin goes away after the game's next save.
2. **Check the night session's changes in game** (section "Night session" below). Nothing there
   needs a code change unless the player sees a problem.
3. **Finish validating live pickups.** Documents, loose Fada, gear box `048`, supply box
   `046`, and a vending-machine can passed in Xion before the transition work. The locked Cyrus
   chest `132` correctly kept its marker while the passcode panel was open. Its successful
   opening is still untested.
4. **Next step: the hover sound.** Map hover labels already passed at all three zoom levels.
   Use the Blueprint paths in `docs/MAP-WIDGET.md`. Native sound hooks crashed the game and are
   forbidden.

## Night session (2026-12-06): crash, memory, UI

### Crash walking back to Xion (HISTORY #23)

`live.lua` kept actor objects between ticks. In Terras Áridas, streaming unloads actors and GC
frees them, and `IsValid()` on a freed object crashed UE4SS (`UObject::IsUnreachable`). Now only
addresses survive between ticks; each pass asks for the live actor list again and checks the name
before reading. `devcmds/test_live.lua` compares the new module with the old one on the same fake
world (7/7). After the fix the walk passed (log times UTC):

| Time | Line |
| --- | --- |
| 06:16:34 → 06:16:40 | `ciclo: #1` Continue → `WasteLandA (132 marcadores)`, compass at 06:16:48 |
| 06:17:06 → 06:17:15 | `ciclo: #2` walk to Xion → `Xion (69 marcadores)`, compass 06:17:22, `pins do mapa: ligados` 06:17:29 |
| 06:17:56 → 06:18:03 | `ciclo: #3` walk back → `WasteLandA (132 marcadores)`, compass 06:18:10 |

Each `mundo estável` came 5.6–6.9 s after LoadMap pre, always with "LoadMap post não veio".

### Memory (HISTORY #24, ENGINE §11)

The mod's Lua heap had grown to 336 MB, with GC steps of up to 113 ms inside a live pass. Two UE4SS
retentions, both measured: the array out-param table of `GetAllActorsOfClass` /
`GetAllWidgetsOfClass` is kept forever with its contents (~85 KB per call with 308 actors), and the
function passed to `ExecuteInGameThread` is never released (a new closure per call leaked
~170–330 bytes). Fixes:
- `live.lua`, `ui.lua` and `mappins.lua` reuse one out table per call site, emptied before each call.
- `main.lua` passes pre-created functions to `ExecuteInGameThread` (observer, live fallback, F7, dev
  channel). The live pass now runs from the compass Tick hook (`shared.gameTick`, every 0.1 s); while
  that tick is stopped (menus, documents), one `ExecuteInGameThread` per second keeps it going.
- `devcmds/test_lifecycle.lua` covers the tick and the fallback (43 checks, all OK).

Results: heap ~2 MB, longest live pass ~9–12 ms, growth 0.02–0.03 KB/s in the Lobby and
0.00–0.18 KB/s idle in a world. A 10-minute idle check in Terras Áridas: +56 KB in 601 s (0.09 KB/s), heap 1.7 → 1.8 MB.

What is left is not a leak but GC work: each actor list still makes ~160 KB of garbage (77 KB for
the list, 72 KB for `:get()` on every item, `devcmds/probe_alloc.lua`), and the Lua GC finishes a
whole cycle inside one live pass, so the longest pass is ~9–12 ms (typical 2–3 ms), once per cycle.
One change and one experiment:
- `live.lua` now reads only addresses that were not in the previous list at reindex (all of them
  again every 60 s). Before, re-reading 308 actors at 30 per pass took 11 passes, longer than the
  5 s reindex, so a list was asked every pass (2/s). After, at the same spot: 0.32 lists/s (97 in
  5 min, counted by `live.stats().envLists`), so GC cycles are ~6× rarer.
  Far from every open marker the list is asked only every 5 s; within 40 m of one, every 0.5 s.
- Lowering the GC step multiplier (25, then 5; `collectgarbage("incremental", ...)`) did not
  spread the cycle: the longest pass stayed at 9–10 ms with 3–4 MB freed inside it. The mod keeps
  the default GC settings. Generational mode was not tried: the exact Lua 5.4 release in this
  UE4SS is unknown, and several 5.4 releases fixed GC bugs that matter most in that mode.

Final check after a fresh start with everything deployed (Continue into Terras Áridas, idle 5 min):
+12 KB in 303 s (0.04 KB/s), longest pass 8 ms (typical 2 ms), 0.36 actor lists/s, peak heap 6.4 MB,
no `erro` in the log.

Measure again with `devcmds/heap_now.lua` (twice, minutes apart), `devcmds/live_reset.lua` and
`devcmds/live_cost.lua`.

### UI restyle (docs/UI-REVIEW.md)

A UI/UX review against the game's own HUD and menus produced `docs/UI-REVIEW.md`. Implemented:
- **Compass** (`ui.lua`): a 460 × 84 blue-black plate (alpha 0.78) with a short cyan hairline on top
  and thin corner brackets; the strip with seven static ticks; the game's own fonts
  (`/Game/Art/Font/Bold`, `Mideum`: their Latin glyphs are Rajdhani, with pt-BR accents) instead
  of Roboto; name in off-white, distance in cyan (amber under 25 m), header
  `Faltam aqui: N` and `+M indisponíveis` in grey; names clipped at 30 characters with `…`;
  chevrons `‹ ›` when the nearest item is off the strip. Logged once: `fonte ...: ok`.
- **Game compass avoidance:** the game has its own track compass (`WB_MainHUD_Track_Set`, top
  center, visible only while an objective is tracked). When it is visible, the mod's compass moves
  down 140 units and logs `bússola do jogo ...`. **Not seen in game yet**: tracking the Xion
  "Caminho" marker did not show the game's compass.
- **Map legend** (`mappins.lua`): a column aligned with the area title block (x 313–752, 4K units),
  header `FALTAM AQUI` in cyan with the total on the right, `+M indisponíveis` below when any, a
  cyan hairline, then icon + name + count (right-aligned) per category, game fonts. Checked by screenshot in Terras Áridas: aligned with the title block, accents fine.
- **Map hover label:** a dark tooltip like the game's own (`Border`, blue-black 0.85), per item the
  name and the category word in grey, items divided by a hairline, `(+N)` beyond four. If the
  `Border` cannot be created, the old loose text with a shadow comes back (log line
  `dica com fundo indisponível`). Checked by screenshot: one item, two stacked items, and at zoom 1.5 (still next to the pin, same size). FPS with the map open stayed at 144.
- **Category colours** (`labels.lua`): can, memory, weapon core and tumbler core got colours that
  no longer collide with the game's cyan and with each other.

### What to test in game

1. Start the game and choose Continue (Terras Áridas). Expected log lines, with no `erro`:
   `fonte /Game/Art/Font/Bold.Bold: ok`, `fonte /Game/Art/Font/Mideum.Mideum: ok`,
   `bússola do jogo: achada ...`. The compass has the dark plate, the cyan hairline and the
   game's font.
2. Play a few minutes in the open world: no periodic hitch. Optional: run
   `devcmds/heap_now.lua`, wait 10 minutes, run it again (expect under 0.2 KB/s), then
   `devcmds/live_cost.lua` (longest pass expected around 10 ms or less).
3. Open the map (menu → Mapa): the legend sits under the "Wasteland / Terras Áridas" block.
   Hover a pin: a dark tooltip with the name and, below it, the category. Hover a cluster: up
   to four items divided by thin lines. Zoom in and out: the tooltip stays next to the pin.
4. Track an objective that shows the game's own compass at the top of the screen (a quest
   objective): the mod's compass should move below it, with the log line
   `bússola do jogo na tela: a do mod desceu`, and back up when tracking stops.
5. Pick up a can or a document: it leaves the compass within about half a second, and the map.
6. Walk or travel between Xion and Terras Áridas once more: no crash, and the compass back about
   10 s after arriving.

## Xion tests and results

The first pickup test is instrumented via `devcmds/trace_pickups.lua`. The running test save
already had Fada (`Xion_10_EnvS_103`), gear box `Xion_10_EnvS_048`, and puzzle chest
`Xion_10_EnvS_132` pending, so there was no restart or restore. The initial trace saw all
three actors valid (respectively `Off`, `Close`, `Close`). It also saw six loaded supply
boxes. These are baseline observations.

- Run the command through the dev channel while idle in Xion. It writes a new
  `out/pickup_trace_*.tsv` and runs for up to six minutes. Run it again to stop early.
  It samples the three named targets and all Xion supply-box markers, including finished
  markers and actors beyond the live detector's radius. The trace records each observed
  `StateTagName` or `IsValid` change with the marker and an actor reference number.
- Ask the player to pick up Fada first. Then test the gear box, successfully solve and open
  the puzzle chest, and open a regular supply box. For each one, note when the reward is
  granted and when the compass pin disappears. Compare the trace with the save-watcher
  log and capture another `probe_envactors.lua` snapshot after the box/chest actions.
- Recorded: the gear box `048` and the regular supply box `046` both stayed valid
  and went from `Close` to `Open` during the interaction. The live detector missed both
  because it gated the read on the database marker position (the gear marker was about
  320 m from its actor). `live.lua` now caches the actor's actual world position at reindex.
  Hot-loaded in the running game and verified: the still-unsaved `046` was picked up
  by the detector on the first nearby scan. Repeated after restarting from the test base:
  the detector marked `046` open at the same moment as the trace, before the save watcher
  applied new facts. The screenshot still showed a supply box at 1 m because a different
  marker (`045`) occupied `046`'s coordinates.
- Fixed the save parser: `EnvStateSlotTag` and `EnvActivate` precede `EnvAlias`, and
  `ActorLocation` follows that alias and its reward state list. The old parser shifted
  locations by one entry. The Lua and Node parsers agree on all 296 locations from the test
  base, and the tracker reload test preserved existing collection facts while replacing
  legacy locations. Applied corrected locations in the running game without another
  restart. Checked with a screenshot at the opened box: the remaining nearest label is
  the document roughly 3 m away.
- Opening and leaving the passcode panel on `096` went through `WaitPuzzle`, `On`, `Close`,
  then `WaitPuzzle`. The same locked interaction on `132` went through `Close`,
  `On`, `Close`, then `WaitPuzzle`, with its actor valid throughout. The marker
  stayed on the compass while the keypad was open. The code from Tommy's memory
  stick in Cyrus's side quest is needed to test an actual opening.
- Fada's marker actor stayed valid and `Off` throughout the pickup. The save subsequently
  confirmed the can. A normal loose can has a separate `BP_Item_Can_C` pickup actor
  (observed for Dionísio C); its known FName array `Arguemnts` supplies the three digits
  of the item alias. Dionísio C's pickup hid the item actor and started its interaction timer
  for about 300 ms, before the actor left the world list and later became invalid. Live pickup
  now follows the exact item alias and that timed interaction signal, kept in memory until
  the save confirms it. Nine checks with simulated actors passed in the game's Lua runtime.
  Verified after restarting with the 00:48 test base: Fada vanished from the compass immediately,
  and the mod logged Can_003 as picked live before the save watcher reported a new write.
- Equipment box `048` passed the fresh opening test. The trace saw `Close → Open` while
  the actor was valid and 1.3 m away. The player saw the marker vanish while the reward
  notification was still visible. The actual opening of `132` is pending the quest code.
- Map hover initially worked only at zoom 1. `WB_Map_Pointer` and our pins share their
  parent and coordinate space. The new hit test compares those local positions directly.
  Hot-loaded and confirmed by the player at all three zoom levels. Next are bosses/elites
  and Tumblers, and lastly the map hover sound.
- Vending cans: the player picked up Macchiato in Xion while its marker was hidden. The
  old marker used the dispensed actor's disabled state and its local position. The ten
  paired vending cans now display at `DetectEnvSpawnAlias`'s machine position, while their
  `AcquireEnvSpawnAlias` remains the completion identity. Checked all positions in the
  generated DB and the four Xion cans against the test-base save. In the running session,
  Macchiato stayed done and the three remaining vending cans became available.
  The player confirmed the vending pins and collected Beemote Vermelho from another
  machine. The log recorded the acquisition actor going Off to On at 1 m before the save.
- The user decided to start a new playthrough. The repeatable 00:48 test base is
  now stored as `Mods/CollectiblePins/out/test-base/StellarBladeSave00_0048.sav`, outside
  the game's rolling backup folder. Two surviving copies of the base matched byte
  for byte before setting aside this reference. The original real-progress save
  could not be located after the test restart. The corresponding collected cache
  still existed and the user was informed.

## World transition incident

| Test | Setup | Result |
| --- | --- | --- |
| Xion → Terras Áridas | CollectiblePins enabled with the original mod configuration | Crash. Local UE4SS symbols point to remote object property access (`UObjectBase::IsA`). |
| Xion → Terras Áridas | First CollectiblePins guard. ConsoleEnablerMod and CheatManagerEnablerMod disabled | Crash. Local symbols point to `UObject::IsUnreachable` during a Lua `IsValid()` check. |
| Xion → Terras Áridas | CollectiblePins and both auxiliary mods disabled | Entered Terras Áridas. Saved and verified the reusable checkpoint. |
| Continue → Terras Áridas | Old LoadMap guard. CollectiblePins enabled, both auxiliary mods disabled | Reached the map and the game stayed responsive. The compass did not return. The log had only recognized `LobbyWorld`. |
| Continue → Terras Áridas | Fix below. Same mod config | **Passed (test A, 2026-12-06).** The guard released, the compass returned and the map hook attached, with no errors. Log order below. The player still has to confirm the map pins and hover by eye. |
| Terras Áridas → Xion → Terras Áridas, walking | Fix below. Same mod config | First walk to Xion **crashed** in `live.lua` (HISTORY #23, not the transition). With that fixed, **passed (test B, 2026-12-06)**: cycles #2 and #3, compass and map pins back each time (section "Night session"). |

Both crash stacks ran inside a Lua callback dispatched from ProcessEvent. The exact Lua call
is unconfirmed. Since the previous session, LoadMap pre suspends world-dependent work, clears
cached actor and widget references, and queued work checks the world address again.

### Diagnosis (2026-12-06, read-only, in the running game)

- After Continue, `mapLoading=true`, `worldReady=false` and `worldAddress=nil` were still
  set about 15 minutes later. So the LoadMap pre callback ran and our post callback never did.
- Cause: in this UE4SS build each LoadMap callback reaches only the first mod that registered
  it. This is upstream issue #1142, fixed by PR #1143 in Jan 2026, long after 47477f8.
  `BPModLoaderMod` (`Mods/BPModLoaderMod/Scripts/main.lua:292`) is enabled, loads before
  CollectiblePins and registers `RegisterLoadMapPostHook`. No earlier mod registers a pre hook.
- Lua hooks present in this build: LoadMap, InitGameState, BeginPlay and EndPlay pre/post.
  There is no EngineTick, ActorTick or ViewportTick hook. `HookBeginPlay = 0`.
- `GameplayStatics:GetRealTimeSeconds(viewport world)` read 913 s and then 916 s in Terras
  Áridas, about 1 ms per call. The world path `E03_WasteLand_P` maps to `WasteLandA`.

### World transition fix (`main.lua`, committed, deployed; tests A and B passed)

- **Start:** LoadMap pre. InitGameState pre/post are fallbacks, and so is a world that changes
  or disappears in the 1 s loop. Each start increments the transition number,
  sets `mapLoading`, and clears the caches of `live`, `ui`, `mappins` and **`icons`**. The
  icon cache called `IsValid()` on textures cached from the old world, which is the same
  pattern as crash 2.
- **End:** during the transition the 1 s loop only samples the persistent roots: cached
  engine → `GameViewport` → `World`, plus `GetRealTimeSeconds` of that world. This clock
  advances only in `UWorld::Tick`, which never runs inside LoadMap, and it starts at 0 for a
  new world. The transition ends when the same world has advanced 2 s (`SETTLE_SECONDS`). A
  LoadMap post alone does not end it. Then the normal path recognizes the world and waits the
  usual 8 s before attaching the compass. Total: about 10–12 s after the world starts ticking.
- `mappins.lua` now checks the map Tick hook in each world and registers it again only if
  the UFunction address changed. `onTick` ignores a second call in the same frame. It is
  unknown whether this build keys Blueprint hooks by pointer or by name.
- Lifecycle log lines start with `ciclo: #N`. They show the callback or sample and the
  seconds since the transition began, with at most 150 lines per session. The parameters
  are never read.
- `devcmds/test_lifecycle.lua` passed 38 checks in the game's Lua. It covers no early release
  while the clock is stopped, release after 2 s of ticking, a post that comes alone, a new
  world at the same address, a world that changes or disappears without a callback, no world
  access during the transition, icon cache reset, and map hook re-registration with frame
  deduplication.

### In-game tests (ask before closing the game; confirm the save is idle first)

**Test A: Continue in Terras Áridas.** The active save is in Terras Áridas. In the session
that was running on 2026-12-06, the save watcher saw only the arrival autosave, with
`+0 novos`. A restore of `StellarBladeSave00_TerrasAridas.sav` is optional for this test. Start the game and choose Continue. Expected log, in this order (the
numbers can shift if the Lobby's own InitGameState is counted as #1):

```
[CollectiblePins] mundo: /Game/Lobby/Lobby -> LobbyWorld (0 marcadores)
[CollectiblePins] ciclo: #1 LoadMap pre: troca de mapa começou; ...
[CollectiblePins] ciclo: #1 viewport ... / InitGameState pre / InitGameState post
[CollectiblePins] ciclo: #1 viewport aponta para outro mundo (relógio do mundo em 0.0 s; ...)
[CollectiblePins] ciclo: #1 mundo estável: ... LoadMap post não veio; retomando (+X s)
[CollectiblePins] mundo: /Game/Art/BG/WorldMap/E03_WasteLand_P/E03_WasteLand_P -> WasteLandA (N marcadores)
[CollectiblePins] bússola atualizada pelo tick de ... / bússola presa ao HUD: ...
[CollectiblePins] pins do mapa: ligados            (after opening the menu → Mapa)
```

The player checks that the compass appears and that the map shows pins and hover labels.
Record the `ciclo:` order and times in this file.

Result of test A (2026-12-06, new code after a restart, Continue from the Lobby). The times
are seconds after LoadMap pre:

| + s | Line |
| --- | --- |
| 0.00 | `ciclo: #1 LoadMap pre` (no transition was counted at startup) |
| 0.24 | `InitGameState pre`, then `InitGameState post` |
| 0.37 | `viewport aponta para outro mundo (relógio do mundo em 0.0 s)` (sampled inside LoadMap) |
| 4.38 | `mundo estável: andou 2.5 s ...; InitGameState post veio, LoadMap post não veio` |
| 5.62 | `mundo: .../E03_WasteLand_P -> WasteLandA (132 marcadores)` |
| 13.6 | `bússola presa ao HUD`, `bússola atualizada pelo tick de ...CH_P_EVE_01_Blueprint_C:ReceiveTick` |
| 14.0–15.1 | `ícones do jogo: ligados`, `ao vivo: 63 marcadores com objeto carregado` |
| 22.5 | `pins do mapa: ligados` (menu opened) |

This confirms in game that our LoadMap post never arrives. A screenshot showed the compass in
Terras Áridas: `Caixa de suprimentos 85 m`, `Colecionáveis aqui: 127 (+5 indisponíveis)`.
The log had no `erro` line.

**Test B: Xion → Terras Áridas trip.** Close the game only with approval and an idle save.
Restore `test-base/StellarBladeSave00_0048.sav` (DEV-WORKFLOW), set its date to now, then
delete `out/collected.txt`. Start the game, choose Continue (Xion), confirm the compass, then
travel to Terras Áridas the same way as in the crashed runs. Expected: no crash, a
`ciclo: #N LoadMap pre` → `mundo estável` → `-> WasteLandA` sequence, the compass back, map
pins with hover at the three zoom levels, and a live pickup that vanishes. If
`pins do mapa: o Tick do mapa mudou de endereço` appears, the class was reloaded and the new
hook took over. Check the return to Xion too, if the route allows it.

If the game crashes, analyze the minidump (DEV-WORKFLOW) and compare the last `ciclo:` line
with the stack.

The active test save was left in Terras Áridas. Both repeatable test saves are held under
`Mods/CollectiblePins/out/test-base/` outside UE4SS's rotating `SaveBackup` folder.
`StellarBladeSave00_0048.sav` is the Xion baseline. `StellarBladeSave00_TerrasAridas.sav`
is the successful Terras Áridas checkpoint. Use the restore procedure in
`docs/DEV-WORKFLOW.md`. The original mod configuration and crash evidence remain local.
The current session has CollectiblePins enabled and both auxiliary mods disabled.

## Enemy drops, ground modules and photo challenges

Asked on 2026-12-06: show on the map what enemies carry (Tumblers etc.), but nothing the game's own
map already shows; then compare our data with Game8's map. Rules and sources are in
`docs/GAME-DATA.md` (sections ItemSpawnTable, Enemies, Photo challenges) and
`docs/DATA-PIPELINE.md` §4.

What was added (`tools/build-collect-db.js` sections 5b, 6 and 7):

| Kind | Markers | Done when |
|---|---|---|
| Enemy drops | 66 | the save's `ZoneNpcStorageList` has the spawn with LifeState 5; for one-off bosses (SaveType `None`), the `Kill_Character_<alias>` achievement |
| Ground items (`ItemSpawnTable`) | 15 drone modules | `bGetStorage` true for the spawn point in `ZoneEventItemStorageList` |
| Photo challenges | 31 | the `PhotoChallenge_<Set>_<n>` achievement; unavailable until `PhotoChallenge_<Set>_Acquire` (the request) |

- Enemy drops count only guaranteed items (DropType `All` at every level): weapon cores, drone
  modules, tumbler modules, records, and the gear bosses/elites also drop (in
  `collect_markers.json` only; the weapon core names the pin). Spawns that come back
  (`ResetZone`, e.g. the WLANight Juggernauts) are skipped.
- One pin per spawn. The same boss placed twice within 15000 units (story fight and rematch) is
  one pin, at the spawn with `EventOnDead`. Treasure drones are never merged.
- Labels say who carries the item: "Módulo de Expansão do Cantil · drone",
  "Núcleo de Arma Danificado · Gigas". Names come from `CharacterStringTable`; treasure drones have
  none, so the label says "drone".
- New category `photo` ("Desafio de foto", icon `PhotoMode/Icons/Icon_PhotoChallenge`). Its FIT
  (0.70) is estimated; measure it with `devcmds/preview_icons.lua`.
- Not detected live: an enemy pin goes away at the game's next save after the kill, not at the
  kill. A ground module goes away the same way.

Results:
- `devcmds/test_enemies.lua` on the Terras Áridas checkpoint: **TUDO OK**. Eidos 7 has 9 of its 10
  enemy pins done; the data drone `DED20_E_CharS_175` is not in that save (never met) and stays
  pending. No Terras Áridas enemy pin done. Butterflies unavailable (request not accepted).
- In game (Terras Áridas): the Tumbler pin next to the first camp shows
  "Módulo de Expansão do Cantil · drone". The legend shows "FALTAM AQUI 140, +15 indisponíveis"
  with Núcleo de arma 4, Módulo de drone 5, Módulo do cantil 1. The compass showed
  "Documento: Xion nº 2 · drone 50 m".

### Comparison with Game8's map (2026-12-06)

Game8's map pins (scratchpad only, never committed) were aligned to world coordinates per region
and matched to our markers by category within 4000 units. Counts are matched / Game8 pins.

| Category | Terras Áridas | Grande Deserto |
|---|---|---|
| Tumbler module | 1/1 | 1/1 |
| Drone module | 4/4 | 3/4 |
| Weapon core | 3/4 | 3/3 |
| Gear | 8/9 | 6/7 |
| Memory stick | 37/37 | 49/52 |
| NieR cans ("Stellar Tear") | 5–6/8 | 6/7 |
| Butterflies (photo) | 10/10 | – |

- The unmatched Game8 pins are not missing collectibles:
  - records given during side missions (Lost Ark, An Eye for an Eye, United People, Keeping
    Secrets) have no fixed place, as already decided;
  - passcode "Unlock" pins are where a passcode is used, not found;
  - the Ocean Maid outfit is a fishing reward, and the Xion body core a quest reward;
  - the rest (NieR cans, one drone module, Raven) are 4000–8500 units off, within the alignment
    error at the map edges. Raven's pin comes from the game data: both Raven spawns are 15000 or
    more units from where Game8 puts the fight.
- Xion's map is stylized and aligns poorly (43/68 matched, median error 1320 units). Every Xion
  miss checked was a quest record or within the error.
- The comparison script and its report stay in the scratchpad. Rerun it from the Game8 map JSON
  if needed; never commit Game8 data.

### What to test in game (enemy pins)

1. Continue in Terras Áridas, open the map near the first camp: a Tumbler pin labeled
   "Módulo de Expansão do Cantil · drone".
2. Hover a boss pin (e.g. Gigas, Brutamontes, Corruptor): "Núcleo de Arma Danificado ·
   <boss>".
3. The legend lists "+15 indisponíveis" (photo requests not yet accepted) and the new lines
   Núcleo de arma, Módulo de drone, Módulo do cantil.
4. Kill the Tumbler and pick up the module. After the game saves (for example at a camp), the
   pin and its compass entry go away.
5. Accept the butterfly photo request in Terras Áridas: the 10 photo pins become available.

## Earlier implementation notes

The numbered sections below preserve completed work and the original implementation plan.
Use the current status and next steps above for the active task.

## 1. Original request for all collectibles (PT-BR)

> infelizmente so mostrar onde ta as roupas não é suficiente pq tem varios items ou caixas que
> desbloqueiam de outros lugares. Quero que vc adicione novos marcadores para essas outras coisas.
> Mas so dos colecionáveis. Coisas que ja mostram no mapa não vejo sentido. Então coisas tipo, cans,
> memorysticks, documents, exteriors (roupas), tudo isso tem que mostrar. Agora waypoints, npc
> shops, camps, etc, essas coisas não precisa

They attached a map legend (from a web map) with these categories:
- Cans, Memorysticks, Documents, Passcodes, Exteriors, Exospine, Gears.
- Body Cores, Beta Cores, Weapon Cores, Drone Modules, Tumbler Modules.
- Camps, Waypoints, NPC Shops, Fishing Spots, Supply Boxes, Chests.

**Include** everything except what the game's own map already shows: camps, waypoints, NPC shops,
and probably fishing spots, which are unclear but treated as excluded.

## 2. Local development setup

- Repo: `C:\dev\stellar-blade-outfitpins` (the local folder kept its old name), GitHub
  `ldallacqua/stellar-blade-collectiblepins`.
- Use `docs/DEV-WORKFLOW.md` for deploy, screenshots, the dev channel and safe save
  restores. Dev mode was active in the session used to inspect the stuck guard.
- The mod folder holds local exports of the game tables. Use `tools/sync-raw.ps1`
  to sync them into ignored `data/raw/` when the builder needs them.
- If resuming on the same machine and chat, local scratch files include
  `work/encounter-sources.json` and `work/trace_rewards.lua`. The latter is an
  untested probe, pending a review and a stable world lifecycle. The tracked
  `devcmds/dump_reward_sources.lua` can regenerate the source tables.

## 3. Original implementation plan and results

### Step 1: extract the localized names ✅ DONE (2026-12-06)

Result: `devcmds/names_collect.lua` read all 379 keys in 0.06 s, standing in Xion. Both string
tables were already in memory, so the "Banco de Dados" fallback was not needed. The command and how
to re-run it are in `docs/DATA-PIPELINE.md` §3. The original plan follows for reference.

`data/name_keys.tsv` lists `<StringTable>\t<key>` for everything `collect_db.lua` still lacks:
- 276 × `StringTable_Records` (record titles, e.g. `Records_DED10_Memory_11_Title`);
- 103 × `ItemStringTable` (cans, gear, exospines, cores).

1. Write a dev command modeled on `devcmds/names2.lua`:
   - For each key, call
     `ktl:TextFromStringTable(FName("/Game/Local/Localize/<Table>.<Table>"), key):ToString()`.
   - Write `out/names_collect.tsv` with lines `key\ttext`.
2. If the result equals the key itself, the string table is not loaded. Ask the user to open the
   in-game "Banco de Dados" (Database) menu once, then retry.
   - **Never `LoadAsset` while a map is loading.** That crashed the game.
3. Embed the key list in the command, or have the command read a file you put in `out/`. The
   command runs with `io` available.
4. `tools/sync-raw.ps1`, then `node tools/build-collect-db.js` again. The "name keys still needed"
   count should drop to ~0.

### Step 2: generalize `tracker.lua` ✅ DONE (2026-12-06)

What was done, beyond the plan below:
- The rules are at the top of `tracker.lua` and in `docs/ARCHITECTURE.md`.
  `tools/analysis/donecheck.js` is the same logic in Node. Keep them in sync.
- **Builder fixes**, found by checking against the user's save:
  - NieR cans start `On`, so `On` no longer counts as picked; only `GetCan` does. Before the
    fix, every NieR can would have vanished.
  - New flag `reward = true` for reward switches, which grant items for an action elsewhere:
    Christmas target drones, epilogue NPCs, quest drones. They count as unavailable while `Off`,
    as in the outfit-only mod. Without the flag, 4 late-game NPC gear rewards and 4 Christmas
    outfits would show as available in Xion.
  - Rich-text markup is stripped from names.
- **`EnvActivate`** is read as a number; 2 = Disable (`devcmds/probe_enum.lua`).
  - Disable on a marker that is not done → unavailable. These are quest-gated objects.
  - Opened boxes are Disable too, but done is checked first.
  - A live state change clears it.
- **Save timing:** until a full save has been read since the Lobby, each save/load context that
  ends re-arms the read. The 3 s idle wait is unchanged. Context transitions are logged. See
  ENGINE notes §7. The SaveObjectManager idea was probed and does not work.
- **Verification**, done without touching the running mod:
  - `tools/debug/savestate.js` turned a copy of the save into a state file;
  - `devcmds/test_tracker.lua` ran the new `tracker.lua` + `collect_db.lua` in the game's
    Lua: the files compile and 10/10 live-rule checks pass;
  - its per world+category counts are identical to `donecheck.js` (81 rows).
- With the save from the moment the user arrived in Xion, the mod would show in Xion:
  - available: 22 documents, 4 cans, 2 gear, 2 outfits, 9 boxes, 3 chests;
  - unavailable: 25, quest/event/NPC-gated;
  - done: 2 outfit boxes.
- `main.lua` still loads `outfit_db.lua`. The new tracker also accepts the old schema: items
  without `unique` count as unique, and markers without `init` are blocked when `Off`.

The original plan follows for reference.

The new marker schema, from `collect_db.lua`:

```lua
{ id = "DED20_EnvS_197",          -- env spawn row (ZoneEnvSpawnTable) or spawn point name
  world = "DrownedEidosDistrict", cat = "document",
  x = 35169, y = -17331, z = 16349, -- may be nil: then fill from the save (ActorLocation)
  init = "Off",                     -- InitStateTag of the object
  records = { { kind = "document", ach = "Ach_Album_Unlock_Item_Records_DED20_Memory_13", title = "..." } },
  states = { "CallPuzzle" },        -- object states that mean "collected"
  names = { "DED20_EnvS_197_alt" }, -- other names the save/hooks may use for the same object
  pickup = "BodyCore",              -- loose pickup: done when that item is added near the marker
  nier = true,                      -- NieR can (shared currency item → state-based only)
  items = { { alias = "Gear_X", unique = true, equip = "", name = "..." } } }
```

Done logic. A marker is collected if **any** of these hold:
1. It has `records` and **every** `records[i].ach` is completed.
   - From the save: `SBAchievement.AchievementList` entries with `bCompleted == true`.
   - Live: the env-state hook. When the object enters one of `m.states`, mark all of its record
     achievements done.
2. `opened[m.id]`, meaning either:
   - the save's `StateInfoList[].bDropedReward` is true; or
   - a live state change into one of `m.states`, or into a state containing "open"/"complete"
     (this is the current behavior).
3. `envState[m.id]` is one of `m.states`. Examples: boxes `Open`, angel remains `On`, NieR cans
   `On`/`GetCan`.
4. All `items` with `unique = true` are owned, if there is at least one.
   - "Owned" means it is in the inventory, has a completed `Acquire_Item_<alias>` achievement, or
     was added live.
   - `equip` is an alternative alias, used for outfit recipes.
5. `pickup`: the live `ServerRequest_ItemBucketItemAdd` reports that alias while the player is
   within ~15 m of the marker. Then set `opened[m.id]`.

Blocked ("indisponível", counted but hidden) if either:
- `envState[m.id] == "Off"` and `m.init ~= "Off"`; this is the current rule, generalized;
- the save says `EnvActivate == "ESBObject_Disable"` for that object (new; read it in `scanOne`).

Do **not** block on the table's `InitActivate` alone. Activation can change mid-session and
nothing hooks it.

Implementation notes:
- `markersById` must index every name in `m.names` as well, for both the save and the hooks.
- Persist the new facts in `out/collected.txt`:
  - add `A <achievement>` lines;
  - keep `I` (items), `E` (opened), `S` (env state) and `P` (position from save);
  - optionally add `D <env>` for disabled envs.
- In `scanOne`, also read `Ach_Album_Unlock_*` achievements and `bCompleted`.
  - Today it reads only `Acquire_Item_*` and ignores `bCompleted`.
  - Read `e.EnvActivate` with a safe ToString on the enum. If that is risky, read it as a byte
    and compare.
- `scanOne` currently counts `roupa=` for marker envs seen. Rename it to something generic.
- Keep the scan cheap. It runs once per load on about 700 env entries.
- `ServerRequest_ZoneEnvChangeState` gives `(guid, envName, stateTag)`. Look up `envName` in
  `markersById` through all of its names.

### Step 3: `main.lua` ✅ DONE (2026-12-06)

What was done:
- `main.lua`:
  - loads `collect_db.lua`, falling back to `outfit_db.lua`;
  - exposes `shared.category/word/color`;
  - `shared.name` = `labels.name(m, tracker)`;
  - the F6 and `carregado:` log texts are generic now.
- Names and colours live in the new `labels.lua`, with the table below and the colours of step 4.
- **Deviation from the plan:** passcodes show only `"Senha"`, because the record title is the
  code itself and showing it would spoil it. A corpse with a passcode and a memory stick shows
  `"Senha + Pen drive: <title>"`.
- `devcmds/test_labels.lua` loads the modules from `out\test\` in the game's Lua. All 4 files
  compile; all 696 markers have a name; no `<tag>` or passcode leaks. Xion names were checked
  by eye.
- `outfit_db.lua` and `tools/build-db.js` stay until step 5 verifies the new database in game.
- `ui.lua` still says `"Roupas aqui"` and draws every pin pink. That is step 4.

The original plan follows for reference.

- `dofile(scriptDir .. "collect_db.lua")` instead of `outfit_db.lua`. Keep the old file until the
  new one is verified, then delete `outfit_db.lua` and `tools/build-db.js`.
- `markerName(m)` by category:
  - Records: `"<Kind>: <title>"`, plus `" (+N)"` when the marker has several records.
  - Item-based (outfit, gear, exospine, can, cores): the first not-yet-owned unique item name,
    plus `(+N)`, exactly as today. Cans get the prefix `"Lata: "`.
  - Plain boxes: `"Caixa de suprimentos"`. Chests: `"Baú"`.
  - If a name is empty, fall back to the category word.
- Portuguese category words, agreed implicitly in the session and adjustable:

  | cat | word |
  |---|---|
  | outfit | Roupa |
  | can | Lata |
  | memory | Pen drive |
  | document | Documento |
  | passcode | Senha |
  | exospine | Exospine |
  | gear | Equipamento |
  | bodycore | Núcleo corporal |
  | betacore | Núcleo beta |
  | weaponcore | Núcleo de arma |
  | dronecore | Módulo de drone |
  | tumblercore | Módulo tumbler |
  | chest | Baú |
  | box | Caixa de suprimentos |

- Expose `shared.category(m)` and `shared.color(cat)` for `ui.lua` and `mappins.lua`.

### Step 4: `ui.lua` (compass) and `mappins.lua` (map) ✅ DONE (2026-12-06, not tested in game)

What was done:
- Compass:
  - each of the 4 pins takes its category colour (`setCat`, set only when it changes);
  - header `"Colecionáveis aqui: N  (+M indisponíveis)"`.
- Map:
  - category colour per diamond;
  - boxes and chests get smaller diamonds (×0.65 / ×0.8) and no labels;
  - other labels show only at `CurrentSize >= 1.4` (`LABEL_ZOOM`), i.e. zoom levels 1.5 and
    2.5;
  - legend at the top left: `"Faltam aqui: N (+M indisponíveis)"` plus one diamond + word +
    count per category present on the page. It goes on the map widget's root `CanvasPanel`;
    if the root is another type, it is skipped with a log line;
  - rebuild guard and address comparison kept;
  - the `mappins.lua:51` nullptr error is guarded by `iconHost()`.
- **Unverified, check in step 5 with screenshots:**
  - the legend's position: `LEGEND_X/Y = 110/330`, 4K units, top-left; and that the root is a
    `CanvasPanel`;
  - label density at zoom 1.5 in Xion;
  - that the colours are distinguishable on the map art.
- Not done (optional, ask the user after the test): a key such as F8 to hide boxes and chests.

The original plan follows for reference.

- Proposed colors, close to the legend the user sent:

  | cat | color |
  |---|---|
  | outfit | pink 1,.45,.78 (the user already likes it) |
  | can | red .95,.25,.25 |
  | memory | blue .3,.5,1 |
  | document | green .35,.9,.45 |
  | passcode | magenta .95,.3,.95 |
  | exospine | purple .65,.4,1 |
  | gear | gold 1,.8,.2 |
  | bodycore | orange 1,.55,.15 |
  | betacore | teal .2,.75,.8 |
  | weaponcore | light pink 1,.7,.8 |
  | dronecore | yellow 1,.95,.3 |
  | tumblercore | salmon 1,.6,.55 |
  | chest | turquoise .25,.85,.7 |
  | box | brown .8,.45,.3 |

- **Compass:**
  - Color each of the 4 pins by its marker's category. Call `SetColorAndOpacity` only when the
    color changes.
  - Header: `"Colecionáveis aqui: N  (+M indisponíveis)"` instead of `"Roupas aqui"`.
- **Map:**
  - Color each diamond by category.
  - Xion alone will have about 70 pins, so show labels only when zoomed in. `map.CurrentSize` is
    1, 1.5 or 2.5; show labels at ≥ 1.5 or only at 2.5, then test.
  - Consider a small legend/count line on the map. It must be created and updated only inside the
    map Tick hook.
  - The overlay rebuild guard (`recentBuilds`) and the address comparison **must stay**.
- Optional, then ask the user: a key (e.g. F8) to hide plain boxes and chests, which are the most
  numerous.

### Step 5: test in game (in progress)

Results so far (2026-12-06, Xion, step 1–4 code):
- Log: `carregado: 696 marcadores em 13 mundos (collect_db.lua)`, `mundo: ... -> Xion (69
  marcadores)`, `pins do mapa: ligados`. No `raiz do mapa é` line, so the legend was built. No
  errors.
- The user's screenshots: the compass shows category colours and names (e.g.
  `Lata: O Americano Machinetta`), header `Colecionáveis aqui: 63 (+4 indisponíveis)`. The map
  shows all pins in colour.
- **Problem:** `save em memória (12 s no mapa): ... env=18 ... (sem save completo)`. After
  Continue only the stub exists. A manual `FindAllOf` at ~40 s found only the stub too. The
  phone-call autosave was not seen by the context polling. Without the save read, 21
  quest-gated objects show as available, e.g. the 4 vending-machine cans
  `Xion_10_EnvS_182..185`. They are at one spot, so their compass pins overlap, and the user
  saw "only the can".
- User feedback on the compass: pins appear and disappear while walking. Cause: it shows the 4
  nearest collectibles, and that set changes as you move. Possible improvements, to discuss: merge
  pins at the same spot, show more pins.

#### Step 5b: Christmas items and the coroutine log error ✅ committed, not deployed

- Deployed step 5a at 03:07 UTC and restarted. `save no disco: encontrado` and, in Xion, the
  compass showed **`Colecionáveis aqui: 42 (+25 indisponíveis)`**, as predicted.
- But each read logged `save no disco: erro ao ler (... lua_instances ...)`: UE4SS functions
  fail inside the mod's own coroutine (ENGINE notes §2). The facts were applied anyway. Fixed:
  only the parse runs in the coroutine.
- The user pointed out that the Christmas items were wrongly unavailable. `Xion_10_EnvS_231..234`
  are the Christmas target drones (presents hanging from drones, shot down). They are `Off`
  until you get close. The builder now treats switches started by `E_Seq_*` as available
  (GAME-DATA). Also `Xion_10_EnvS_235`, under the tree, is now "Vestido Natalino" instead of a
  plain box. Expected Xion with the 23:52 save: 46 missing / 21 unavailable / 2 done.
- Next: deploy and restart **when the user says it is OK** (they are playing), then check that
  the log has no `erro ao ler` and the compass shows 46 (+21) or fewer.

#### Step 5a: read the save file ✅ deployed 2026-12-06 03:07 UTC

- `savefile.lua` (see ARCHITECTURE and ENGINE notes §7) + `tracker.applySave` + the watcher
  loop in `main.lua`. The in-memory read now runs only if the file was not read.
- `devcmds/test_savefile.lua`, on a copy of the 23:52 save, in the game's Lua:
  - same lines as `savestate.js`, except extra positions of duplicate non-marker names;
  - read 6–10 ms, parse 18 ms, longest step 10 ms; a truncated save is rejected;
  - watcher + tracker from a clean state: Xion 42 missing / 25 unavailable / 2 done, the same as
    `donecheck.js`.
- **Next:** deploy (`tools/deploy.ps1`), restart the game (only right after the user saved), then
  check:
  - the log has `save no disco: encontrado` and `save no disco: +N novos [...]` a few seconds
    after the mod loads, and no `save em memória` line;
  - the compass header in Xion: `Colecionáveis aqui: 42 (+25 indisponíveis)`, if the user has
    collected nothing new since 23:52;
  - after a save at a camp, a new `save no disco` line.
- Then the rest of step 5: a map screenshot for the legend, the user picks up a document or can,
  and the compass feedback.

Original checklist:

The user is in **Xion**. The current database has there: about 30 documents, 8 cans, 5 memory
sticks, 8 outfits, 6 gear, plus boxes and chests.

1. Deploy with `tools/deploy.ps1`. It copies all `CollectiblePins/scripts/*.lua`, including the new
   `labels.lua` and `collect_db.lua`. The running game keeps the old code until it restarts.
2. **Ask the user before restarting the game.** Suggest saving at a camp first. Do not
   hot-load: all four modules changed, and their hooks cannot be unregistered.
3. In the log, check:
   - `carregado: 696 marcadores em 13 mundos (collect_db.lua)`. If the line says
     `outfit_db.lua`, the new database failed to load; the reason is logged just before.
   - `mundo: ... -> Xion (69 marcadores)`;
   - `save: jogo carregando/gravando` / `save: jogo livre (N s no mapa, ocupado por M s)`;
   - `save em memória (N s no mapa): +K novos [... reg=R ... desativados=D]`. It must not
     say `(sem save completo)`. If it does, check whether a later camp save triggers
     `nova tentativa`.
   - `pins do mapa: ligados` when the menu opens. There must be no `raiz do mapa é ...` line,
     which would mean no legend.
   - no `bússola erro` / `pins do mapa: erro`.
4. Take a screenshot of the HUD and of the map with `tools/debug/capwin.ps1`. Compare pin positions
   against the game's own icons.
5. Ask the user to pick up a document or can and check that it disappears.
6. Watch for crashes (see `tools/debug/crashwatch.sh`).

## 4. Open questions and pending items for the user

- **1 s hitch when closing a menu.** The user asked whether the mod causes it. It is not the old
  map-widget leak, which came later. F6 is *not* a valid test because the hooks still run. Test by
  setting `CollectiblePins : 0` in `mods.txt` and comparing. Not done yet.
- Whether plain supply boxes and chests should show by default. They are the bulk: 233
  boxes/chests vs 463 real collectibles.
- Seen in `UE4SS.log` during session 2, with the old code. Neither crashed the game:
  - **Save read missed the full save.** Entering Xion from the lobby, the read happened about
    22 s after entering (`01:06:29` → `01:06:51` UTC). It found only a stub:
    `env=18 ... (sem save completo)`.
    - Cause: the game saves on arrival; the save file's time matches. The context stayed busy
      until about 19 s, and the 3 s idle wait pushed the read past the point where the full
      save is gone.
    - Mitigated in step 2: each later save re-arms the read until one full read succeeds, and
      the context timings are now logged.
    - **In step 5, check the log lines `save: jogo carregando/gravando`, `save: jogo livre` and
      `save em memória (N s no mapa)`.**
    - Reads kept missing in step 5, so the mod now parses the save file (step 5a). Do not
      shorten the idle wait of the memory fallback without evidence: reading during a
      load/save crashed the game.
  - **`mappins.lua:51` error.** `Tried calling a member function but the UObject instance is
    nullptr`, in `build` → `AddChildToOverlay`, from the map tick. `pcall` caught it.
    Guarded in step 4 (`iconHost()`). Confirm in step 5 that it is gone.
- Fishing spots: probably not wanted, since the game map shows them. Confirm.
- Reward switches set by quests/NPCs (epilogue gear in Xion, quest drones in WasteLandB) are
  hidden while `Off` (counted as unavailable). The Christmas drones are shown since step 5b. If
  the user wants to know the others exist, show them in a different style instead of hiding
  them. Ask.
- **User questions from 2026-12-06** (answered in chat):
  - Outfits from quests or shops are not shown at all (no fixed place in the data). Quest-gated
    boxes are counted as unavailable and hidden.
  - Game8 categories not shown: camps, waypoints, shops and fishing spots, by design. Weapon
    cores, tumbler modules and the drone modules from enemies are shown since the afternoon of
    2026-12-06.
  - **The user wants icons instead of drawn diamonds** ("vai ser MUUUITO melhor"), and decided:
    **the game's own icons first**, then bosses. Plan: try the game's own icon textures first (`SetBrushFromTexture`, only textures already loaded, exact
    paths, no blind `StaticFindObject`). Fallback: our own original PNGs loaded with
    `KismetRenderingLibrary:ImportFileAsTexture2D` inside a tick. Never copy Game8's icons.
- Known gaps:
  - Records from quest rewards and Xion NPCs are intentionally not mapped. Records carried by
    treasure drones are mapped on the drone's spawn.
  - Outfits given as quest rewards are not mapped.
  - NG+ variants are not modeled.
  - About 73 markers have no harvested position. They appear once the save gives an
    `ActorLocation`. Most are night-variant worlds (DEDNight, WLANight, MENight) and AbyssLab.

## 5. Numbers from the last build (for sanity checks)

`node tools/build-collect-db.js` printed, per category, on 2026-12-06. The output line was
`markers: 808 records 276 cans 64 pickups 19 enemies 66 photos 31 { noWorld: 33, noPos: 47 }`.

| category | count |
|---|---|
| memory | 171 |
| document | 92 |
| can | 64 |
| outfit | 44 |
| gear | 35 |
| photo | 31 |
| dronecore | 28 |
| passcode | 23 |
| weaponcore | 22 |
| betacore | 20 |
| bodycore | 19 |
| tumblercore | 15 |
| exospine | 12 |
| box | 178 |
| chest | 54 |

Xion: 30 documents, 8 cans, 5 memory sticks, 9 outfits, 6 gear, 1 passcode, 11 photo challenges, 1 weapon core, 8 boxes, 3 chests.

Worlds covered: Xion, WasteLandA, WasteLandB, DrownedEidosDistrict, DEDA, SpaceElevator,
MatrixEleven, AltesLab, AbyssLab, Beach, DLCMatrix13, ForbiddenAreas_01, DEDNight, WLANight.

There are no name keys left to extract (`name keys still needed: 0`).

A reference web guide for cross-checking counts and positions was suggested by the user:
Game8's Stellar Blade collectibles pages (`https://game8.co/games/Stellar-Blade/archives/451346`).
