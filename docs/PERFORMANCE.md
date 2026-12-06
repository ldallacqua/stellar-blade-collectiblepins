# Performance: how the mod's cost is measured, and what it costs

The user's requirement (2026-12-06): the mod must cost the game as little as possible while it
runs. A short stutter when the mod first sets itself up in a new area is acceptable, but none is
better. Every claim below comes from a measured run; the runs are listed in "Results".

## Tools

| Tool | What it does |
|---|---|
| `CollectiblePins/scripts/perf.lua` | The mod's own measurements. Off unless `MOD\out\perf.txt` exists when the mod loads (its first line is the run's tag). Off, `frame()` is an empty function and `run()` a plain `pcall`. |
| `devtools/FrameProbe` | A separate dev-only UE4SS mod that runs only `perf.lua` on the same Ticks. It measures frames with CollectiblePins off, which gives the baseline for an A/B comparison. Never ship it. |
| `tools/debug/perf-ab.ps1` | Sets up one run with the game closed: CollectiblePins on/off, FrameProbe on/off, the tag in both `out\perf.txt`. `-NoModPerf` runs the mod without its measurements. |
| `MOD\out\gc.txt` | `incremental` runs the mod with Lua's incremental collector instead of the default generational one, for comparison. |
| `devcmds/probe_costs.lua` | Time and Lua garbage per call for each kind of game access (property read, UFunction call, actor list, GC). |
| `devcmds/probe_rootloc.lua` | Checks that `RootComponent.RelativeLocation` and the camera's `CameraCachePrivate.POV` give the same values as the UFunctions, and times both. |
| `devcmds/probe_icon_cost.lua`, `devcmds/probe_find_cost.lua` | First and second `StaticFindObject` of each icon texture. |
| `devcmds/probe_clock.lua` | Resolution and cost of `os.clock` (1 ms steps, ~80 ns per call). |

### What `perf.lua` reports

Every 10 s: one `desempenho 10 s [tag]` line in `UE4SS.log` and one row in `out\perf.tsv`.

- **Frame time**: the interval between two consecutive Ticks of the player character's Blueprint
  `ReceiveTick`, or of the map widget's `Tick` while the game menu is open. It reports fps, p50,
  p95, p99 and the maximum.
- **Hitches**: a frame of at least twice the median. Up to 6 per window are logged with what the
  mod did in that frame and whether the garbage collector ran (`coletor liberou N KB`). FrameProbe
  logs the same hitches as `mod parado`, because it cannot see the mod's work.
- **Before/after**: the average of frames in which the mod did work against frames in which it
  did not. If the mod's work hurt, the first average would be higher.
- **Each part of the mod**: count, average, maximum, frames over 1 ms and 4 ms, and ms per second.
  Parts:
  - `async:x` runs on LoopAsync threads, in parallel with the game.
  - Names with a colon (`montar:textos`, `mapa:pinos`, `live:objetos`) are sections inside
    another part. `perf` is the measuring itself. Neither counts in the mod's game-thread total.
- **Lua memory**: the heap, KB allocated per second, and the collections that landed inside a
  frame.

`os.clock` moves in 1 ms steps. A single 0.3 ms measurement shows as 0 or 1 ms, but the average of
many is right, because the clock's phase is random. Maximums are rounded to the millisecond.

## Protocol for an A/B run

1. Close the game safely. Confirm the save file's LastWriteTime is not changing, then call
   `CloseMainWindow()` (DEV-WORKFLOW).
2. Run `tools\deploy.ps1`, then `tools\debug\perf-ab.ps1 -Mod on|off -Probe on -Tag <name>`.
3. Start the game and click Continue. Stand still for at least a minute where Continue leaves you
   (the same spot every run). Then:
   - open the menu and the Map tab, zoom in and out, and close the menu;
   - walk for a while if the run is about walking.
4. Copy `UE4SS.log`, `MOD\out\perf.tsv` and `Mods\FrameProbe\out\perf.tsv` to the scratchpad
   before the next run. The game appends to the TSVs.
5. Compare only the windows with the run's tag, and only windows taken in the same situation
   (standing still, map open, walking).
6. When done, restore the normal setup:
   - `FrameProbe : 0` in `mods.txt`;
   - delete `MOD\out\perf.txt`;
   - no `gc.txt`.

## Results (Terras Áridas, frame cap 144 fps, 2026-12-06)

Standing still at the Continue point:

| Run | What changed | Compass per update | Mod on the game thread | Lua allocation |
|---|---|---|---|---|
| A1 | Mod off (FrameProbe only) | — | — | — |
| B1 | Before this work | 1.75 ms, ~29 times/s | 57–61 ms/s (6%) | ~840 KB/s |
| C1 | Property reads, allocation-free paths, version-keyed caches; incremental GC | 0.49 ms | 16–17 ms/s | 230 KB/s |
| C3 | Camera POV cache, RootComponent location, lazy HUD lookup | 0.23–0.25 ms | 7.8–9 ms/s (0.8%) | ~300 KB/s |
| C4 | Generational GC restarted after the first build, lists released after each pass, zoom fix | ~0.25 ms | ~8 ms/s | ~220 KB/s |
| C5 | Icon and font prewarm at world recognition | ~0.25 ms | 6.9–8.1 ms/s (0.7–0.8%) | 180–260 KB/s |
| C6 | Prewarm moved into the loading screen; first map pin build spread over frames | ~0.25 ms | 7.1–8.1 ms/s (0.7–0.8%) | 240–270 KB/s |
| C7 | Logs which icons are missing in the loading screen (only `Icon_Can_s`), with retries | — | — | — |
| C8 | Final: the late can icon is skipped in the loading screen, no retries | ~0.25 ms | 7.5–9 ms/s (0.75–0.9%) | 210–240 KB/s |

With the mod on, frames with mod work average the same as frames without (C5: 6.96 vs 6.94 ms).
fps stays at 143.9 and p99 at 8 ms.

**Soak (C5)**: the game stood idle for 2 h 50 min with the mod on.
- Frame time and mod cost: 143.94 fps, p99 8.01 ms, mod 7.7 ms/s on average.
- Memory: the mod's heap stayed between 5 and 14 MB, with no growth.
- Hitches: 169 in 1018 windows, 50 of them in a frame where the mod had done work. FrameProbe saw
  the same hitches. Only 10 windows had a frame over 20 ms.

**Map**:
- The mod's per-frame map work went from 0.13 ms (B1) to 0.05 ms (C4).
- Zooming dropped the game to ~120 fps with 12–14 ms frames (C3). It now stays at 144 fps with a
  5 ms maximum (C4 onward).

**Walking (C3)**: compass 0.25 ms, mod about 8 ms/s.

### Hitches the mod causes when entering an area

| Moment | B1 | C4 | C5 | C8 (now) |
|---|---|---|---|---|
| Loading screen (+0.3 s; not visible) | — | — | — | 219 ms (2 fonts + 10 icons, ~18 ms each) |
| World recognized (~6 s after the load starts, a few seconds after the game's own entry stutter) | 221 ms (HUD attach) | 203 ms | ~370 ms (fonts + 11 icon lookups) | 198 ms (`Icon_Can_s` only), **first entry of the session only** |
| Compass build (~8 s later, while playing) | 449–461 ms | 147 ms | 34 ms | 34 ms |
| First map pin build (game paused in the menu) | ~80 ms | 390 ms (icons looked up lazily) | 68 ms of a 94 ms frame | 49 ms frame (overlay 7 ms + first 12 pins and the legend 25 ms), then ≤5 ms frames (C6) |

Later entries in the same session cost about 0 for the lookups: the second lookup of a path is
free (`devcmds/probe_icon_cost.lua` after entry: 0.0 ms for every icon the mod uses).

The ~350–475 ms hitch on the first menu open of a session is the game's own: run A1 shows it with
the mod off.

## What made the difference

Costs were measured with `devcmds/probe_costs.lua` and `probe_rootloc.lua`. ENGINE notes §4 lists
them.

1. **UFunction calls replaced by property reads.**
   - A UFunction call costs more on bigger classes: 514 µs for `K2_GetActorLocation` on the player
     character, 160 µs for `GetControlRotation`, 71 µs for each camera getter.
   - The same values come from reading properties: the camera's `CameraCachePrivate.POV` and the
     actor's `RootComponent.RelativeLocation` when it has no `AttachParent`. Each read costs about
     18 µs.
2. **Doing nothing when nothing changed.**
   - The tracker has a version number, bumped on every change. The compass's nearest-marker
     selection and the map's pin list are recomputed only when it changes.
   - Texts, positions and scales are set only when they change.
   - The live reader runs twice a second, or ten times a second when a loose can is within 5 m.
3. **Allocating less.** Lua garbage was the hidden cost: every collection runs on whatever thread
   allocates next, often the game thread.
   - Static functions are passed to `pcall`, instead of a new closure each time.
   - Tables are reused, and allocation-free comparisons are used for the map hover.
   - The live reader's actor lists are released after each pass (HISTORY #28).
   - The save-busy check makes no new tables.
4. **The generational collector, restarted after the first build.**
   - The incremental collector ran big cycles: 6–7 MB collections, ~14 ms frames.
   - Generational mode set when the mod loaded made bad early major collections (8.5 and 6.2 MB),
     because the setup data was still young.
   - Re-entering generational mode after the first compass build keeps collections at 1–4 MB
     (HISTORY #29).
5. **Map zoom.** During the zoom animation (~1–2 s) the map scale changes every frame:
   - scale changes under 0.3% are not applied;
   - at most 40 pins are rescaled per frame, in rotation;
   - a pin's position is set only when it changed.
6. **First lookups moved out of play.**
   - The first `StaticFindObject` of a path in a session costs 20–200 ms, even for an object that
     is already loaded. The second costs about 0.
   - A lookup that finds nothing costs 120–230 ms, growing as the load progresses. A first lookup
     that finds a texture loaded early (present in the loading screen) costs ~18 ms. One that finds
     a texture loaded with the world costs about as much as a miss: `Icon_Can_s` 198–240 ms, the
     unused `scan_*` icons ~195 ms. This looks like a walk over the object list that stops at the
     match, but that is not confirmed.
   - The 10 icon textures that exist in the loading screen and the 2 fonts are looked up there
     (`prewarmLoading`, at InitGameState post), hidden by the loading screen.
   - The can icon `Icon_Can_s` exists only once the world streams in (`icons.lua` `LATE`). It
     is looked up when the world is recognized, once per session: the one visible lookup left.
     No can texture that is always loaded exists (`devcmds/probe_can_icons.lua`: the
     can-collection textures are not loaded in the world).
   - Before, all of these fell into the compass build while the player was already moving.
7. **The first map pin build spread over frames.** Creating a pin costs ~0.45 ms. At most 12 are
   created per frame, so ~150 pins take ~13 frames instead of one 68 ms frame.

## Known remaining costs

- **After a save file is written**: the mod reads the ~5 MB file into one Lua string and parses it
  over several steps on a LoopAsync thread. The string lives long enough to reach the collector's
  old generation, so only a major collection frees it, a few seconds later: 7.6 MB in one
  collection, one ~14 ms frame (C5).
  - The game's own frames reach 16–18 ms regularly in the same windows.
  - Avoiding it would need a parser that streams the file instead of holding it whole.
- **The first menu open**: the game's own hitch, not the mod's.
- **FrameProbe's own heap** grew by ~72 KB/s in the C5 soak (476 MB after almost three hours),
  while CollectiblePins, hooking the same Tick with the same `perf.lua`, stayed flat.
  - FrameProbe runs one full collection ten minutes after its first measured frame and logs
    `heap: A KB -> B KB`. In C8 it read 21253 KB -> 7176 KB (17 ms), so it is both:
    - its collector barely ran (14 MB of garbage freed at once);
    - it still kept ~7 MB after ten minutes, about 12 KB/s or ~80 bytes per hooked frame. The
      cause is not found.
  - It is a dev tool and does not ship. Keep FrameProbe runs short (minutes), and read its fps and
    frame times, not its heap.
