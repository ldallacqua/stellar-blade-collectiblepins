# Data pipeline: from the game to `collect_db.lua`

```
game (running, dev channel)                       repo
──────────────────────────                        ────
devcmds/dump_tables.lua, dump_album.lua  ──►  out/tbl_<T>.tsv + out/rows_<T>.txt ─┐
tools/make-harvest-cmd.js → out/cmd.lua  ──►  out/harvest_<tag>.tsv               ├─► tools/sync-raw.ps1 ─► data/raw/
devcmds/names2.lua (+ names for new keys) ──► out/names.tsv / names_collect.tsv   ┘
                                                     │
                     node tools/build-collect-db.js ─┴─► CollectiblePins/scripts/collect_db.lua
                                                         data/collect_markers.json, data/name_keys.tsv
```

`out/` is the mod's folder in the game directory,
`<SteamLibrary>\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\Mods\CollectiblePins\out\`.

`data/raw/` is git-ignored because it holds game data. It currently contains:

| Kind | Files |
|---|---|
| Tables | `tbl_*.tsv` + `rows_*.txt` for ZoneEnvSpawnTable, ZoneEnvTable, RewardGroupTable, ItemTable, ItemSpawnTable, EventItemTable, EventSpawnTable, CharacterTable, CanTable, ShopTable, ShopItemTable, ZoneTable, WorldTable, WorldMapTable, ZoneCampTable, IsolatedAreaTable, AlbumTable, AchievementTable |
| Harvests | `harvest_<tag>.tsv` for AltesLab, B07, E03, E04, E05, F01, F02, MatrixXI. AbyssLab, C05, Epilogue, G03 and Persistent came out empty. |
| Names | `names.tsv`: cosmetics, current language + English. `names_collect.tsv`: everything else the collect builder names (records, items, enemies, photo albums) |

## 1. Dumping DataTables (in game)

- `devcmds/dump_tables.lua`:
  - For each table, read the row struct's properties with `RowStruct:ForEachProperty`, including
    super structs.
  - Read every column with
    `DataTableFunctionLibrary:GetDataTableColumnAsString(dt, FName(col))`.
  - Write `tbl_<T>.tsv`. Row 1 of each column may repeat the column name; it is skipped.
- Row names come from `GetDataTableRowNames(dt, out)` → `rows_<T>.txt`.
- **Use only tables already loaded** (`StaticFindObject`). `devcmds/dump_album.lua` is the safe
  template; the original fell back to `LoadAsset`, which is dangerous.
- Cost: up to ~2 s of freeze for the biggest tables. Warn the user.

## 2. Harvesting object positions (in game)

- `node tools/make-harvest-cmd.js <paklist.txt> <folderRegex> <tag> <out cmd.lua>` builds a
  command that:
  1. `LoadAsset`s every level-design sub-level of one world folder (`_LD`, `Respawn`, `_P`…);
  2. walks `ForEachUObject` for actors in those levels that have `EnvActorName` or
     `SpawnPointName`;
  3. writes `kind key level x y z class` from `RootComponent.RelativeLocation`;
  4. runs `obj gc`.
- `paklist.txt` comes from `node tools/debug/list-paks.js "<game>\SB\Content\Paks" paklist.txt`,
  which lists IoStore `.utoc` and v11 `.pak` paths.
- This uses `LoadAsset`. **Run it only standing idle in a world, never during loading.** It worked
  that way, but it is heavy, and the user should be told first.
- Rows at (0, 0, 0) are template copies; the builder ignores them.

## 3. Names (in game)

- `devcmds/names2.lua`:
  - `KismetTextLibrary:TextFromStringTable(FName("/Game/Local/Localize/ItemStringTable.ItemStringTable"), key)`
    in the current language;
  - then `KismetInternationalizationLibrary:SetCurrentCulture("en", false)` for English, which is
    not saved;
  - then the culture is restored.
- The game language is Portuguese (Brazil).
- `devcmds/names_collect.lua` reads the names for everything else the collect builder needs, in
  the game's language and in English (the same culture switch as `names2.lua`):
  1. Copy `data/name_keys.tsv` to `MOD\out\`. The builder writes every key the database names
     there, as `<StringTable>\t<key>`.
  2. Stand in a world and run the command through the dev channel. It writes
     `out/names_collect.tsv` as `key\ttext\tEnglish text`. Keys of a table that is not in memory
     keep what a previous run found.
  3. Run `tools/sync-raw.ps1`, then `node tools/build-collect-db.js`. The builder must print
     `name keys still needed: 0` and `names without English text ...: 0`.
  - The builder writes the English text as `name_en`, `title_en` and `enemy_en` next to `name`,
    `title` and `enemy`, only when it differs. `labels.lua` picks one by the game's language.
  - The command skips a string table that is not in memory instead of loading it.
  - On 2026-12-06, in Xion, `StringTable_Records` and `ItemStringTable` were both already in
    memory. All 379 keys took 0.06 s. Later that day, in the Wasteland, 496 keys in both
    languages took 0.11 s, and the culture was back to `pt-BR` afterwards.
  - If the command reports a table as not loaded, open the in-game "Banco de Dados" menu once
    and run it again.
  - Enemy names come from `/Game/Local/Localize/CharacterStringTable` (keys such as
    `Char_M_Raven_Name` from CharacterTable's `Name` column). On 2026-12-06, in the Wasteland,
    it was already in memory; `devcmds/probe_stringtables.lua` lists the loaded string tables and
    which of them holds a key.

## 4. Building

- `node tools/build-collect-db.js`: the current, all-collectibles builder. It documents its rules
  at the top and prints counts per category and world.
- `node tools/find-sources.js --json data/sources.json` and `node tools/build-db.js`: the legacy,
  outfit-only pipeline that produced `outfit_db.lua`.

Builder rules in short:
- Records:
  - `AlbumTable` → achievement → (ChangeState, ZoneEnvSpawnAlias, EnvState) → world object.
  - Category = MemoryStick → `memory`, Document → `document`, PassCode → `passcode`.
  - Done = all of the marker's record achievements.
- Cans: `CanTable` → Acquire/Detect object. Done = item owned.
  - For paired vending cans, position comes from the enabled machine (`DetectEnvSpawnAlias`).
    The dispensed actor (`AcquireEnvSpawnAlias`) supplies the pickup state and can start
    disabled while the machine is already usable.
  - NieR cans: done = state `GetCan` or dropped.
  - They start `On`. Until 2026-12-06 the builder also counted `On` as done, which would have
    hidden every NieR can.
- Boxes:
  - Every `Env_SupplyBox*`, plus any object whose reward groups (resolved through nested groups)
    contain a notable item.
  - Category = best item: outfit > exospine > cores > gear > passcode > can > document > memory.
    Otherwise `chest` for locked/puzzle/countdown boxes, or `box`.
  - Done = `Open`/dropped, or all *direct, unique* items owned.
  - A non-box object that grants notable items is a **reward switch**. If a level sequence
    (`E_Seq_*`) starts it, its reward tags become `states`. Otherwise it gets `reward = true`,
    and the tracker counts it as unavailable while it is `Off`. See GAME-DATA.
  - `REWARD_OVERRIDE`: boxes whose reward group is missing from the table.
    `Xion_10_EnvS_235` → `b_Xion_Box11` (Santa Dress, `BS_Christmas_01`), one of the two presents
    under the Xion tree.
- Text: rich-text markup is stripped, e.g. `Capítulo 1-<StoryTitle_1>β</>` → `Capítulo 1-β`.
  Unfilled placeholders such as `<Item_Records_WLB_Memory_40_Name>` become `''`, and the mod
  falls back to the category word.
- Sanity check: no marker may count its own `init` state as done. On 2026-12-06 the count was 0.
- Angel remains: `bodycore`/`betacore`, done = state `On`.
- Loose pickups (EventItemTable, SaveType Save): gear, exospine, cores. Done = picked near the
  marker (live).
- Ground items from `ItemSpawnTable` (15 drone modules): row name = spawn point, zone from the
  prefix. Done = `bGetStorage` true for that spawn point in the save.
- Enemy drops (`EventSpawnTable` + `CharacterTable` + `RewardGroupTable`): only drops of
  DropType `All`, at every nesting level. SaveType `ResetZone` spawns are skipped (they
  respawn). One marker per spawn, except a single Boss/Elite character within 15000 units, which
  merges. Done = LifeState 5 in the save, or the `Kill_Character_<alias>` achievement for
  spawns of SaveType `None`.
- Photo challenges: `PhotoChallenge_<Set>_<n>` achievements on a `ZoneEnvSpawnAlias`. Done =
  the achievement; unavailable until `PhotoChallenge_<Set>_Acquire` is complete.
- Skipped:
  - test levels;
  - worlds `None` and `SysTest_P`;
  - corpses' skill-point rewards;
  - boxes whose only notable content is a can that has its own marker.

## 5. Re-checking against the real save

- `node tools/debug/savescan.js <copy of save>.sav > envs.tsv` writes alias, state and dropped.
- `node tools/analysis/statejoin.js . envs.tsv '<regex on env type>'` shows the state
  distribution per object type.
- `node tools/debug/savestate.js <copy>.sav > state.txt` writes the full collected state in the
  `collected.txt` format.
- `node tools/analysis/donecheck.js state.txt [World] [--list]` applies the tracker rules and
  prints done / unavailable / open per world and category.
