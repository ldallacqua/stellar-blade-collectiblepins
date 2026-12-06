# Development workflow

Paths below use placeholders:
- `GAME` = `<SteamLibrary>\steamapps\common\StellarBlade\SB\Binaries\Win64`;
- `MOD` = `GAME\ue4ss\Mods\CollectiblePins`.

On the original machine `<SteamLibrary>` is `C:\Program Files (x86)\Steam`.

## Deploy

```powershell
powershell -ExecutionPolicy Bypass -File tools\deploy.ps1            # copies CollectiblePins\scripts\*.lua to MOD\scripts
powershell -ExecutionPolicy Bypass -File tools\deploy.ps1 -Game "D:\SteamLibrary\steamapps\common\StellarBlade\SB\Binaries\Win64"
```

- UE4SS loads mods at game start.
- To pick up changes, either restart the game (ask the user first) or hot-load through the dev
  channel.
- `MOD\..\mods.txt` must contain `CollectiblePins : 1`.

Launch and close. Prefer a graceful close, which the game handles like closing its window. First
check that the save is not being written: its LastWriteTime must not change over a few seconds.
Do not print the save path; it contains the SteamID.

```powershell
(Get-Process SB-Win64-Shipping).CloseMainWindow()
```

After Continue, the title menu's Continuar button is at about (150, 427) in a 1456×819 screenshot.
Kill only with the user's OK, since it loses unsaved progress:

```powershell
Start-Process "steam://rungameid/3489700"
Get-Process SB-Win64-Shipping, SB, crs-handler -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
```

## Repeat tests with the same items (save backup restore)

User request, 2026-12-06: "fecha o jogo e restaura o backup ... aí conseguimos ir testando mais
vezes os mesmos itens, fala isso pra próxima IA também". To test pickups again on the same items:

1. The reference copy of the 00:48 test base is `MOD\out\test-base\StellarBladeSave00_0048.sav`.
   It predates Fada (`Xion_10_EnvS_103`), the gear box `Xion_10_EnvS_048`, document
   `Xion_10_EnvS_210`, puzzle chest `Xion_10_EnvS_132` and the supply box. The mod reads it
   as `item=66 reg=31 abertos=55 desativados=89`. Keep reference copies of important saves
   outside `ue4ss\SaveBackup\`: files in that folder can disappear across launches.
   `MOD\out\test-base\StellarBladeSave00_TerrasAridas.sav` is the separate checkpoint for
   the Terras Áridas transition and enemy-reward tests. Confirm the required reference copy
   before shutting down the game. The user intends to start a new playthrough after the tests.
2. Tell the player and get approval before closing the game. Verify the save timestamp has
   settled and that the game is no longer writing the save before closing it.
3. Copy the backup over `%LOCALAPPDATA%\SB\Saved\SaveGames\<id>\StellarBladeSave00.sav` and set
   its date to now, so Steam Cloud treats the local file as the newest. Never print or commit the
   `<id>` folder name.
4. Delete `Mods\CollectiblePins\out\collected.txt`. The mod only ever *adds* collected facts, so
   without this the restored items would stay hidden. It is rebuilt from the save file on the
   first parse (log `save no disco: +N novos [...]`).
5. Start the game. Check that the first parse matches the chosen checkpoint. Confirm the
   active world after Continue. For the current transition regression, use the checks in
   HANDOFF under "World transition incident".

## The in-game dev channel

1. Create `MOD\out\dev.txt`, with any content, and (re)start the game. The log shows
   `modo de desenvolvimento ligado`, and `out\cmd_ready.txt` is written.
2. Write Lua to `MOD\out\cmd.lua`. Within about 1 s it is executed in the game thread and deleted.
   Output goes to `MOD\out\cmd_result.txt`.
3. Inside the command you have:
   - `out(...)`, which writes a result line;
   - `log(fmt, ...)`, which writes to UE4SS.log;
   - `writeFile(name, text[, mode])`, relative to `out\`;
   - `db`, `tracker`, `ui`, `shared`, `current`, `scriptDir`, `outDir`, `getPc()`;
   - all UE4SS globals (`StaticFindObject`, `FindAllOf`, `RegisterHook`, `FName`…).
4. Bash pattern:

   ```bash
   rm -f "$MOD/out/cmd_result.txt"; cp mycmd.lua "$MOD/out/cmd.lua"
   for t in $(seq 1 30); do sleep 1; [ -f "$MOD/out/cmd_result.txt" ] && break; done; cat "$MOD/out/cmd_result.txt"
   ```

5. The command runs from `ExecuteInGameThread`, so **do not touch widgets in it**. It is fine to
   register a hook that touches widgets in its tick.

**Hot-loading a module:**

```lua
local m = loadfile(scriptDir .. "mappins.lua")()
m.install(shared)
m.attach(getPc())
```

- Hooks from previously loaded copies stay registered. Use the `_G` indirection pattern, or
  neutralize the old copy with `debug.setupvalue`.
- Widgets the old copy created stay in the tree. Remove them from the end with `RemoveChildAt`;
  see `devcmds/clean_map_overlays.lua`.

**Turn dev mode off** when finished: delete `MOD\out\dev.txt`.

Ready-made commands are in `devcmds/`; see its README for which ones are safe.

## Performance runs

See docs/PERFORMANCE.md for the tools, the A/B protocol and the results. In short:

```powershell
powershell -ExecutionPolicy Bypass -File toolsdebugperf-ab.ps1 -Mod on -Probe on -Tag C6-example
```

The results are in the `desempenho` lines of `UE4SS.log`, in `MODoutperf.tsv` and in
`ModsFrameProbeoutperf.tsv`. Afterwards set `FrameProbe : 0` in `mods.txt` and delete
`MODoutperf.txt`.

## Logs

- `GAME\ue4ss\UE4SS.log` holds the mod's lines (`[CollectiblePins] ...`), hook registrations, and Lua
  errors.
- Useful lines:
  - `carregado: N marcadores em M mundos`;
  - `mundo: <path> -> <alias> (N marcadores)`;
  - `save em memória: +N itens [... env=E roupa=R aberta=O; X ms] (busca Y ms)`;
  - `bússola atualizada pelo tick de ...`;
  - `pins do mapa: ligados`;
  - `item obtido: ...`, `caixa aberta: ...`.

## Screenshots of the game window

```powershell
powershell -ExecutionPolicy Bypass -File tools\debug\capwin.ps1 -Out C:\temp\shot.png
```

- Uses `PrintWindow` and works with the borderless DirectX window, even in the background.
- The window is 3840×2160 on the original machine. The PNG is saved at half size; `-Full` keeps
  the full resolution (release screenshots).
- The NVIDIA performance overlay (top-left) is drawn into the capture. Cover it before publishing.
- English screenshots on a PT-BR install: run `devcmds/culture.lua` (the game's menus and the mod
  switch to English in memory), open what you need, then run it again with `WANT = "pt-BR"`.
- Screenshots are game imagery: keep them out of git. The README's images are assets of the
  `media` release on GitHub.
- If desktop control refuses to click because another window is in front (on 2026-12-06 the
  Spotify widget of the Xbox Game Bar, `SpotifyXboxGamebarWebView`), ask the user before closing
  it.

## Crash analysis

1. Watch for the game process to disappear, e.g. `tools/debug/crashwatch.sh`.
2. Take the newest folder in `%LOCALAPPDATA%\SB\Saved\Crashes\` → `UE4Minidump.dmp`.
3. `node tools/debug/dmp.js UE4Minidump.dmp` prints the exception code, address, module+offset,
   and a heuristic stack.
4. For exe offsets: `node tools/debug/natives.js "GAME\SB-Win64-Shipping.exe" <rva-hex>...` gives
   `execXxx` names.
5. Faults in `UE4SS.dll` = our Lua did something forbidden (ENGINE notes).
6. For `UE4SS.dll` offsets: `powershell -ExecutionPolicy Bypass -File toolsdebugsym.ps1 0x<offset>...`
   resolves them with `UE4SS.pdb` through Windows' `dbghelp.dll`.
7. A `LowLevelFatalError` such as "GameThread timed out waiting for RenderThread" is a hang, not
   a fault. Look at every thread's stack, not just the faulting one: the render and RHI threads
   waiting on the GPU, with no UE4SS frame, means the game or the driver hung (HISTORY #32).

## Reading the save offline

Copy `%LOCALAPPDATA%\SB\Saved\SaveGames\<SteamID64>\StellarBladeSave00.sav` somewhere first.
Never touch the original. Then:

```bash
node tools/debug/savescan.js copy.sav > envs.tsv        # alias \t state \t dropped
node tools/analysis/statejoin.js . envs.tsv 'Corpse|Records|SupplyBox'
node tools/debug/savestate.js copy.sav > state.txt      # collected.txt format: I/A/E/S/D/P lines
node tools/analysis/donecheck.js state.txt [World] [--list]   # tracker rules, counts per world+category
```

Keep the copy and `state.txt` outside the repo, e.g. in a temp folder. They hold the user's
progress.

## Testing tracker logic without restarting the game

The game's Lua 5.4 can run pure-Lua tests through the dev channel. `devcmds/test_tracker.lua`
loads fresh copies of the modules from `MOD\out\test\`, never the running mod's scripts. It
registers no hook and touches no game object.

1. Copy `CollectiblePins\scripts\{main,tracker,collect_db}.lua` to `MOD\out\test\`.
2. Write `MOD\out\test\test_state.txt` with `savestate.js` from a save copy.
3. Run `test_tracker.lua` through the dev channel. It checks that the files compile and runs the
   live-rule checks.
4. Diff `MOD\out\test\result.tsv` against `donecheck.js` columns 1–6. They must be identical.
   They were on 2026-12-06.

## Analysis scripts

`tools/analysis/*.js` take the repo root as the first argument. They were used to discover the
data rules:

| Script | Purpose |
|---|---|
| `cats.js` | items by category |
| `envtypes.js` | object types |
| `events.js` | loose pickups |
| `envrows.js` | sample rows of a type |
| `coverage.js` | harvest coverage per world |
| `album*.js` | records → achievements → objects |
| `cans.js` | can mapping |
| `boxcats.js` | box contents |
| `statejoin.js` | save states per type |
