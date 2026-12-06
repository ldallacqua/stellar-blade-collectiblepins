# HANDOFF: exactly where work stopped

Last updated: 2026-12-06 (live pickup fixes deployed, in-game verification in progress).

Work happens on branch `feat/all-collectibles`. `main` still has the outfit-only mod.

## Current test: Xion pickup trace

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
  now stored as `Mods/OutfitPins/out/test-base/StellarBladeSave00_0048.sav`, outside
  the game's rolling backup folder. Two surviving copies of the base matched byte
  for byte before setting aside this reference. The original real-progress save
  could not be located after the test restart. The corresponding collected cache
  still existed and the user was informed.

## Enemy reward investigation

`devcmds/dump_reward_sources.lua` reads selected columns of the loaded EventSpawnTable,
CharacterTable and SpawnGroupRuleTable, one column per game-thread call. The raw tables
stay outside git. This yielded 3,608 event spawn rows, 644 character rows and 20 group rules.

- Join EventSpawnTable.CharacterAlias to CharacterTable.RewardGroupAlias when the spawn row
  has no RewardGroup override. The stages use SpawnPointName in the level harvest and ZoneAlias
  to find a world position. There are repeat/test spawns and duplicate encounter actors, so
  use the concrete story spawn rather than treating every row as a separate reward.
- The relevant drops are in the World bucket and have the Save override. A defeat and a
  claimed item are distinct events. ZoneNpcStorageList in the save contains EventSpawnId,
  CharacterDataAlias and LifeState. The WorldEventItemMap had only authored EventItemTable
  pickups in the Xion test save, not enemy rewards. Investigate SpawnPocketArray in the
  save and the actual SBItem actor before and after collecting the reward.
- All sampled Xion characters reported zero for BroadcastSpawnInfo.EventSpawnId in the
  running game. The field is useful for investigating other spawns, but do not assume
  that it supplies a usable runtime ID in single player.
- For the next test, copy the stable save when the user reports arriving in Terras Áridas
  (`WasteLandA`) and put it beside the Xion reference, under `Mods/OutfitPins/out/test-base/`.
  Preserve both references. Capture an intact encounter, then the drop on the ground,
  then the pickup. WLA_10_E_CharS_137 and WLA_10_E_CharS_138 provide module examples.
  This is still under investigation and the mod has no new enemy reward pins deployed.

## 0. TL;DR

- **Working and deployed (on `feat/all-collectibles`):** all collectibles.
  - Compass bar at the top of the HUD (`ui.lua`) and pins on the in-game world map
    (`mappins.lua`), coloured per category.
  - Collected state from the save file on disk (`savefile.lua`) plus live reads of nearby
    objects' state (`live.lua`, since 2026-12-06; the old live hooks never fired).
  - Data from `collect_db.lua` (696 markers in 13 worlds).
  - Session 1 (outfits only): the user loved the map pins ("Exatamente isso que eu queria").
- **Next, decided by the user on 2026-12-06** (verbatim: "use os icones do proprio game
  primeiro, e depois vamos ver os chefes"):
  1. ✅ **Icons from the game itself instead of drawn diamonds** (`icons.lua`, ARCHITECTURE,
     ENGINE notes §8). On the map: hot-loaded and checked with screenshots (icons, legend
     position). Compass: checked after a restart (log `ícones do jogo: ligados`, screenshot). Our
     own PNGs only if the game's icons ever fail.
  2. **User feedback on the icons, 2026-12-06** (verbatim, abridged): "tamanhos meio
     inconsistentes ... a caixa de itens ficou bem pequenininha", "não gostei dessa borda preta
     ... deixa só o ícone", "só mostrar o texto do coletável se eu passar o cursor em cima",
     "peguei o foguete para colônia e não sumiu nem do mapa nem da bússola".
     - ✅ No backing; every icon scaled to the same visible size (`icons.lua` FIT/scale). New
       textures without the baked black square for can, exospine, gear and cores. Compass checked
       with a screenshot after a restart.
     - ✅ (deployed, **map not checked in game yet**) Map names only on hover, from
       `PointerPosition` (MAP-WIDGET, "The map pointer and hover").
     - ✅ (deployed, **not checked with a pickup yet**) Live detection: `live.lua` reads
       `StateTagName` of nearby marker objects 10×/s. Cause of the bug: the RPC hooks never
       fire, so a pickup showed up only at the next save (HISTORY 19).
     - The investigation crashed the game once (native hooks on engine sound functions,
       HISTORY 20). Never again: ENGINE notes §2.
  - **Testing setup (2026-12-06, user request):** the save was restored to the test base (the
    backup of the 00:48 save), so the failed pickups can be repeated on the same items. Repeat
    this whenever needed: DEV-WORKFLOW, "Repeat tests with the same items". The user's real
    progress before the restore is in `SaveBackup\*_antes-de-restaurar.*`. Restore it at the end,
    after asking the user.
  3. **Next steps, in this order** (user, 2026-12-06: "deixa esse do som pra depois ... depois do
     resto que é mais importante"):
     1. Check in game. User test results, 2026-12-06 (second round):
        - A document disappeared at once ✅ (`Xion_10_EnvS_210 Off -> On (1 m)`).
        - A gear box ("baú", `Xion_10_EnvS_048`) and a can did **not**: no state change was
          logged; both showed up only at the next save. Likely causes, fixed and hot-loaded but
          **not yet re-tested**: the can's actor is destroyed on pickup (now "Sumiu" within 10 m
          counts as picked); the box's actor was (re)indexed already `Open`, so the baseline
          was wrong (now the save's state is the baseline, and the reindex runs every 5 s).
          If boxes still fail, log every `StateTagName` change of nearby boxes (any distance)
          to see what a box goes through when opened.
        - The first map hover fix still worked only at zoom 1. The corrected local-coordinate
          comparison is now deployed and verified at all three zoom levels (MAP-WIDGET).
        - Third round (after the hot-loaded fixes), user report and what the log/tracker showed:
          - "a lata que eu peguei ainda tá mostrando, a fada": the can is `Xion_10_EnvS_103`
            (`Can_003`). Right after, the tracker had `Can_003` owned and `isDone = true`, so
            it should be hidden now (the save probably confirmed it after the user looked).
            No `Sumiu` line was logged: the can's actor did not vanish within 10 m, or it had
            not been indexed. **Open:** find what a can's actor does on pickup (log every
            `StateTagName` change and `IsValid` of the nearest can each tick, any distance).
          - "peguei um documento novo. Sumiu na hora" ✅ (documents work).
          - "o baú que eu peguei antes dos seus fix ainda mostra": not investigated (the earlier
            "baú" was the gear box `Xion_10_EnvS_048`, which is done; this may be another one).
          - "peguei uma caixa de suprimentos. Não sumiu na hora": the only live change logged was
            the puzzle chest `Xion_10_EnvS_132` (cat chest, `states = {Open}`):
            `Close -> On -> Close -> WaitPuzzle` at 1 m. None of these is "Open", so nothing was
            marked. Either the user opened a box whose actor was not indexed, or boxes do not
            pass through `Open` while the player is near. **Open:** log all live changes of
            boxes/chests (no radius, no done filter) while the user opens one, and check
            `envactors.txt` (`devcmds/probe_envactors.lua`) before and after.
          - The saves logged right after showed `+0 novos` (item=68, abertos=56): the save had
            not caught the box yet either.
     2. **Bosses/elites** (weapon cores: reward groups `m_*_elite*` / `m_*_boss`) and probably
        Tumblers (tumbler/drone modules: `e_tumbler_*`). Map pin icon candidate:
        `Map/Pin/Icon_Pin_Monster` (loaded).
     3. **Later: the game's hover sound on our map pins.** Candidate: call `map:IconHover()` /
        `map:IconUnHover()` from the map Tick (MAP-WIDGET). Do not hook engine sound functions.
- **In progress:** extending everything to *all* collectibles.
  - The data side is done. `node tools/build-collect-db.js` generates
    `OutfitPins/scripts/collect_db.lua` with 696 markers across 13 worlds. Each marker has a
    category, a position, a rule for when it counts as collected, and its Portuguese name.
- **Done in session 2:**
  1. ✅ Localized names. All 379 keys were read in game (`devcmds/names_collect.lua`), and the
     builder now prints `name keys still needed: 0`.
  2. ✅ `tracker.lua` generalized: records, states, disabled objects, reward switches, loose
     pickups (step 2 below).
  3. ✅ `main.lua` loads `collect_db.lua`, with `outfit_db.lua` as a fallback. The new module
     `labels.lua` holds the names and colours per category (step 3 below).
  4. ✅ Category colours in the compass and on the map. On the map, labels show only when zoomed,
     boxes and chests are small and unlabeled, and a legend lists the counts. The
     `mappins.lua:51` nullptr error is guarded (step 4 below).
- **In progress:**
  5. Test in game (steps 5, 5a, 5b below). Steps 1–4 are deployed and work. The in-memory save
     read never found the full save, so `savefile.lua` now reads the save file on disk (5a,
     deployed and verified). The Christmas drones and the Santa Dress box were fixed in 5b.

## 1. The user's latest request (verbatim, PT-BR)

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

## 2. State of the user's machine right now

- The repo is cloned at `C:\dev\stellar-blade-outfitpins`. Session 1 worked in a temporary app
  folder; do not look for it.
- The game is running in Xion with the step 1–4 code (deployed 2026-12-06 02:46 UTC). The
  save-file code (step 5a) is not deployed yet.
- Session 2 left these files in the mod's `out/` folder:
  - `name_keys.tsv` and `names_collect.tsv`. `sync-raw.ps1` copies the second one into
    `data/raw/`.
  - `out/test/`: copies of the modules, `test_state.txt` and `copy.sav` (both are the user's
    progress) for `devcmds/test_tracker.lua` and `test_savefile.lua`. Delete `out/test/`
    when it is no longer needed.
- **Dev mode is ON.** `Mods/OutfitPins/out/dev.txt` exists. Leave it on while developing. Turn it
  off at the end by deleting `dev.txt` and tell the user.
- Deployed `scripts/`: the step 1–4 versions. Not deployed yet: `savefile.lua` and the
  `tracker.lua` / `main.lua` changes of step 5a.
- The mod's `out/` folder in the game directory also holds every raw dump. Copy them into
  `data/raw/` with `tools/sync-raw.ps1` before running the builders. This includes the new
  `tbl_AlbumTable.tsv`, `tbl_AchievementTable.tsv` and the matching `rows_*.txt`.

## 3. Exact next steps (do them in this order)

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

1. Deploy with `tools/deploy.ps1`. It copies all `OutfitPins/scripts/*.lua`, including the new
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
  setting `OutfitPins : 0` in `mods.txt` and comparing. Not done yet.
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
  - Game8 categories not shown: weapon cores (drop from elites/bosses: reward groups
    `m_*_elite*`, `m_*_boss`), tumbler modules and most drone modules (from Tumblers:
    `e_tumbler_*`), plus camps, waypoints, shops and fishing spots by design.
  - **The user wants icons instead of drawn diamonds** ("vai ser MUUUITO melhor"), and decided:
    **the game's own icons first**, then bosses. Plan: try the game's own icon textures first (`SetBrushFromTexture`, only textures already loaded, exact
    paths, no blind `StaticFindObject`). Fallback: our own original PNGs loaded with
    `KismetRenderingLibrary:ImportFileAsTexture2D` inside a tick. Never copy Game8's icons.
- Known gaps:
  - Records unlocked by items with no fixed place (tumbler drops, quest rewards, Xion NPCs) are
    intentionally not mapped.
  - Outfits given as quest rewards are not mapped.
  - NG+ variants are not modeled.
  - About 73 markers have no harvested position. They appear once the save gives an
    `ActorLocation`. Most are night-variant worlds (DEDNight, WLANight, MENight) and AbyssLab.

## 5. Numbers from the last build (for sanity checks)

`node tools/build-collect-db.js` printed, per category, on 2026-12-06. The output line was
`markers: 696 records 276 cans 64 pickups 4 { noWorld: 33, noPos: 42 }`.

| category | count |
|---|---|
| memory | 171 |
| document | 84 |
| can | 64 |
| outfit | 43 |
| gear | 35 |
| betacore | 20 |
| bodycore | 19 |
| passcode | 14 |
| exospine | 12 |
| dronecore | 1 |
| box | 179 |
| chest | 54 |

Xion: 30 documents, 8 cans, 5 memory sticks, 8 outfits, 6 gear, 9 boxes, 3 chests.

Worlds covered: Xion, WasteLandA, WasteLandB, DrownedEidosDistrict, DEDA, SpaceElevator,
MatrixEleven, AltesLab, AbyssLab, DLCMatrix13, ForbiddenAreas_01, DEDNight, WLANight.

There are no name keys left to extract (`name keys still needed: 0`).

A reference web guide for cross-checking counts and positions was suggested by the user:
Game8's Stellar Blade collectibles pages (`https://game8.co/games/Stellar-Blade/archives/451346`).
