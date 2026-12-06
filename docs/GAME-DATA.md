# Game data: tables, save format, achievements, object states

All tables are UE DataTables under `/Game/Local/Data/<Name>.<Name>`. String tables are under
`/Game/Local/Localize/<Name>.<Name>`.

The tables were dumped from the running game into `data/raw/` (git-ignored); see DATA-PIPELINE.
`tools/tables.js` loads them as `{ _row: <row name>, <column>: <string> }`.

## Worlds and zones

- `WorldTable`: world alias → `UMapPath`. The mod gets the current world from
  `PlayerController:GetWorld():GetFullName()` (`World /Game/.../E04.E04` → path → alias).
- `ZoneTable`: zone → `WorldAlias`. A world object's zone is `ZoneEnvSpawnTable.Zone`, or the
  first entry of its `ZoneList`.

| World alias | Map | Note |
|---|---|---|
| Xion | E04 | the city hub |
| WasteLandA | E03_WasteLand_P | Wasteland |
| WasteLandB | E05_GreatDesert_P | Great Desert |
| DrownedEidosDistrict | F02 | Eidos 7 |
| DEDA | F01 | |
| DEDNight | F02_Night | |
| SpaceElevator | B07 | Eidos 9 |
| MatrixEleven | Matrix_XI | |
| MENight | Matrix_XI_Night | |
| WLANight | WasteLand_Night_P | |
| AltesLab | AltesLab_P | |
| AbyssLab | AbyssLab_P | |
| Nest | C05 | |
| Beach | G03 | |
| Epilogue | Epilogue_P | |
| LobbyWorld | Lobby | main menu |
| DLCMatrix13 | MXIII_P | |

There are also test worlds (`LV_Test*`, `SysTest*`, `CombatTest*`). Ignore them.

## Items: `ItemTable`

- Key columns: `Name` (string key in `ItemStringTable`), `Category`, `CategoryTag`, `SaveType`,
  `EquipmentAlias`.
- Categories that matter:

| Category | Count | What |
|---|---|---|
| NanoSuit, EarRing, FaceAccessory, Hair, Drone, Adam, Lily | | Cosmetics. Recipe with tag CostumeDesign = outfit design. |
| ExoSpine | 24 | Exospines. Unique. |
| Gear | 156 | Gear. Unique per alias. |
| Core | 7 | BodyCore, betacore, WeaponCore(_Damaged), DroneCore, TumblerCore, GearCore (Omnibolt). **Stackable**: owning one says nothing about a given box. |
| Can | 49 | Collectible cans. Unique. Plus Money_Nier for NieR cans. |
| Record | 40 | Only some records are items. Most records are not items (see Album). |

## World objects: `ZoneEnvSpawnTable` (4431 rows) and `ZoneEnvTable` (154 types)

- **Row name** = the object's spawn alias, e.g. `Xion_10_EnvS_240`. The save and the hooks use
  this name. Some rows also have `EnvActorName`.
- `EnvAlias` = the object type, e.g. `Env_SupplyBox_Normal01`, `Env_RecordsObject`,
  `Env_Corpse_CallPuzzle`. `ZoneEnvTable[EnvAlias].EnvType` is the class (ESBENV_Switch, Camp,
  Can, Progress…), and `StateTagNameList` gives its states.
- `InitStateTag` (initial state), `InitActivate` (`ESBObject_Enable`/`Disable`).
- `RewardTagNameN` / `State_RewardGroupN`, N = 1..10: entering state RewardTagNameN drops reward
  group N.
- `PuzzleInputText1`: for `Env_RecordsObject` it holds the record alias,
  e.g. `Records_DED20_Memory_13`.
- `SpawnPosition` is almost always (0, 0, 0). **Positions come from the level harvest**
  (DATA-PIPELINE) or from the save's `ActorLocation`.
- `Description` is a Korean designer note, e.g. `[서브시체]` = sub corpse, `[기록물] 단말기` =
  records terminal.

Collectible-relevant object types and their spawn counts (all worlds, test levels included):
- **Supply boxes:**
  - `Env_SupplyBox_Normal01` (137), `_Normal02` (86), `_Recipe01_Down` (42),
    `_Exospine01_Down` (14), `_Can01` (21), `_Small01` (7);
  - Display (locked) boxes: `_Display01/02_*` (Passcode, KeyPattern(Hard), Defrag);
  - `_Countdown`, `_Lock`.
- **Corpses** (memory sticks / passcodes): `Env_Corpse_CallPuzzle` (186), `Env_Corpse_SP` (74),
  `Env_Corpse_Passcode_Hint` (12), `Env_Passcode_Hint` (3).
- **Documents:** `Env_RecordsObject` (72), `Env_EnvState_CallPuzzle` (some),
  `Env_VendingMachine_NewsPaper` (6), `Env_RobotObject`.
- **Cores:** `Env_AngelRemains_BodyCore` (23), `Env_AngelRemains_BetaCore` (20).
- **Cans:** `Env_Can` (40), `Env_Can_Item` (13), `Env_Can_Nier` (19), `Env_CanCollection` (2),
  `Env_VendingMachine_Fake_Can` (12).
- **Camps** (not wanted, already on the game map): `Env_Camp_*`, `Env_SaveCamp`.

### Object states and what "collected" looks like

Observed in the user's real save (`tools/debug/savescan.js` + `tools/analysis/statejoin.js`):

| Object type | Initial state | After collecting |
|---|---|---|
| Supply boxes (all) | `Close` | `Open` + `bDropedReward` |
| Locked boxes | `lock` | `Open` + `bDropedReward` |
| Corpses (CallPuzzle / SP / Passcode_Hint) | `Off` | `On` + `bDropedReward` (skill points) |
| Angel remains (body/beta core) | `Off` | `On` |
| `Env_RecordsObject` (documents) | `Off` | **stays `Off`**: use the record achievement |
| `Env_Can`, `Env_Can_Item`, Fake_Can | `Off` | no reliable change seen; use the can item / achievement |
| `Env_Can_Nier` | **`On`** (table `InitStateTag`) | `GetCan`, which drops the reward. `On` is the untouched state. Not seen in a real save yet: the user has not reached the Wasteland. |
| `Env_EnvState_2Phase` / `_3Phase` reward switches | `Off` | `On` / `A` / `B`, the reward tag (see below) |

- The **transient state `CallPuzzle`** is entered while reading a record. The record achievement
  fires on it.
- A state of `Off` on an object whose initial state is not `Off` means "not available now" (event
  disabled, not reached yet).
- **Reward switches** (`Env_EnvState_2Phase/3Phase` without records) are not pickups. They grant
  items in some state. Two kinds (builder, since 2026-12-06):
  - **Started by a level sequence** (a `TagEventList` with `E_Seq_*`): the player can do it on
    the spot. No `reward` flag, so `Off` is available, and the reward tags go into `states`.
    Xion `Xion_10_EnvS_231..234`, the Christmas target drones: `Off` until you get close, `A`
    while flying, `B` when shot (present dropped). They used to be hidden as unavailable, and
    the user saw that was wrong.
  - **Everything else**: `reward = true`, and the tracker counts it as unavailable while it is
    `Off`. Examples, from the Korean `Description`:
    - Xion `Xion_10_EnvS_080/121..123`: epilogue NPC rewards ("after phase 5");
    - `WLB_30_EnvS_042/043`: sub-quest 039 drone rewards, started by `E_EnvC_*`;
  - `DED30_EnvS_002`: request 015 drop pod.
- **`EnvActivate`** (`ESBObjectState`: None 0, Enable 1, Disable 2) works together with
  `ZoneEnvSpawnTable.InitActivate`:
  - Objects that a quest or request turns on start Disabled. Examples, from the Korean
    `Description`:
    - Xion memory sticks `[SQ21] 방주 미션6 시체`;
    - `[의뢰008]` request terminals;
    - `[SQ39]` records.
  - Opened boxes also become Disabled, e.g. Xion `Xion_10_EnvS_143`, `Open` + Disable. So Disable
    alone does not mean "unavailable". The tracker checks done first, then treats Disable on a
    marker that is not done as unavailable.
- The user's save on 2026-12-06, arriving in Xion, counted with `tools/debug/savestate.js`:
  - 372 achievements, 345 completed, 69 of them `Ach_Album_Unlock_*`;
  - no `Acquire_Item_*` entry with `bCompleted == false`;
  - 720 env entries: EnvActivate Enable 468 / Disable 251 / None 1.

## Rewards: `RewardGroupTable`

- Rows grouped by `Group`. A row gives `ItemAlias`, or, if `ItemAlias == None`, refers to
  sub-group `GroupAlias` (nested, e.g. `b_goldbox_Gear2` = random gear).
- `DropType`: All, RandomEach, RandomWeight…
- Group names hint at box type: `b_standard_*` = normal box, `b_goldbox_*` = gold box/chest.

## Database records: `AlbumTable` (524 rows) + `AchievementTable` (2751 rows)

- `AlbumTable` columns:
  - `AlbumType`: MemoryStick (186), Document (114), PassCode (23), Character, Native, Fish, Nier,
    PhotoChallenge, ETC;
  - `GroupName`: region or document sub-category;
  - `Name`: title key in `StringTable_Records`, e.g. `Records_DED10_Memory_11_Title`;
  - `AchievementUnlocked`, e.g. `Ach_Album_Unlock_Item_Records_DED10_Memory_11`.
- `AchievementTable[AchievementUnlocked]` says how it unlocks:
  - **Most records:** `EventType = ChangeState`, `CategoryType = ZoneEnv`,
    `ParamType1 = ZoneEnvSpawnAlias` (`ParamValue1` = the world object),
    `ParamType2 = EnvState` (`ParamValue2`, usually `CallPuzzle`, sometimes `Open`).
    → **That world object is the marker. The achievement tells when it was collected.**
  - Some go `Complete Achievement X_Popup` → `Acquire Item <record item>`. Those items come from:
    - tumbler drops (`e_tumbler_Data_*`);
    - quests (`SQ_042_*` memory sticks from elite enemies);
    - Xion NPCs.
    They have no fixed world place, so they are not mapped.
  - Two documents come from envs `WLB_30_EnvS_042/043`, state `A`, through reward groups.
- Mapping results with the current data:
  - 72 documents and 180 memory sticks map to world objects. 175 of the memory sticks are
    `Env_Corpse_CallPuzzle`.
  - 14 passcodes, some on the same corpse as a memory stick.
- Cans: `Acquire_Item_Can_XXX` achievements. NieR: no per-can achievement.

## Cans: `CanTable` (67 rows)

- Columns: `ItemAlias`, `StringKeyTitle` (in `ItemStringTable`), `DetectEnvSpawnAlias` (the can
  object), `AcquireEnvSpawnAlias` (where it is picked, if different), `AchievementAlias`.
- Marker position = Acquire object if present, else Detect object.
- Collected = the can item is owned (`Acquire_Item_Can_XXX`, inventory, or live item add).
- `Can_Nier_1..17` all give `Money_Nier`, which is stackable and not saved. Collected = object
  state `On`/`GetCan`.
- `Env_SupplyBox_Can01` boxes release a can that already has its own marker. The builder skips
  those boxes to avoid duplicates.

## Loose pickups: `EventItemTable`

Items spawned at a spawn point (`SpawnPointName` → `SP` rows in the harvest):
- Mostly BetaCrystal, ammo and potions.
- A few gear, exospines and cores with `SaveType = Save`. These are mapped as `pickup` markers.

## Placed item spawn points: `ItemSpawnTable` (663 rows)

Only `ItemAlias` and `ItemCount`; the row name is the spawn point (`WLA_30_E_ItemS_015`, an `SP`
row in the harvest) and its prefix is the zone (`Zone_WLA_30`). Almost all are materials, Beta
crystals, ammo and potions. The 15 `DroneCore` rows are the drone modules lying on the ground
(two in Terras Áridas, two in the Great Desert, matching the guides). They are `pickup` markers.
The save keeps them per spawn point (see `ZoneEventItemStorageList` below).

## Enemies: `EventSpawnTable` (3608 rows) + `CharacterTable` (644 rows)

- `EventSpawnTable`: `ID` (int, the save's `EventSpawnId`), `SpawnPointName` (`SP` row in the
  harvest), `CharacterAlias` (`("N_TumblerDrone2")`), `Zone`, `SpawnType`, `SaveType`,
  `RewardGroup` (override), `EventOnDead`, `CheckAchievements`.
- `CharacterTable` (row = character alias): `Rank` (`Boss`, `Elite`, `Normal2`...), `Name` (key in
  `CharacterStringTable`; treasure drones have none), `RewardGroupAlias`.
- Reward = the spawn's `RewardGroup`, else each character's `RewardGroupAlias`. Only rows with
  `DropType` `All` (all the way down nested groups) are guaranteed drops.
- What drops something worth a pin (80 spawns before filtering):
  - treasure drones: `N_TumblerDrone*` → `TumblerCore` (tumbler / "Cantil" module, group
    `e_tumbler_tumblercore`), `N_InitDrone*` → `DroneCore` (`e_tumbler_dronecore`), `N_DataDrone*` →
    one record (memory stick, document or passcode, e.g. `e_tumbler_Data_16`);
  - bosses and elites: `WeaponCore` or `WeaponCore_Damaged` plus gear.
- `SaveType`: `Save` (the save keeps its `LifeState`), `ResetZone` (comes back on zone reset: the
  9 night Juggernauts in `WLANight`, farmable, not collectibles), `None` (one-off bosses such as
  the three Wasteland elites, Gorgon and two `DEDA` fights; the save does not keep them, but
  `Kill_Character_<alias>` completes).
- `CheckAchievements` is not a spawn gate: the Terras Áridas drones list
  `Complete_Quest_Quest_Epic_11`, which the checkpoint save has not completed, and they are spawned.
- Skipped: `MatrixEleven_Demo`, test worlds, worlds `None` and `SysTest_P`.

## Photo challenges: `PhotoChallenge_*` achievements

- `PhotoChallenge_<Set>_Acquire` (`Acquire` of `Quest_Request_029..032`) is accepting the request.
- `PhotoChallenge_<Set>_<n>` (`Complete` of a `ZoneEnvSpawnAlias`) is one photo; the spawn is an
  `Env_PhotoChallengeDecal_C` placed in the level (`ENV` row in the harvest; it is not in
  `ZoneEnvSpawnTable`). Sets: Butterfly (10, Terras Áridas), Fish (10, Great Desert), Cat (10,
  Xion), MemoryOfXion (1, Xion).
- Titles: album rows `PhotoChallenge_<Set>_<nn>` → `Records_Photo_*_Title_V2` in `StringTable_Records`.

## The save file (GVAS)

- Path: `%LOCALAPPDATA%\SB\Saved\SaveGames\<SteamID64>\StellarBladeSave00.sav`.
- Uncompressed GVAS with an `EVAS` header. **Never write to it. Read copies only.**
- In memory: class `SBSaveGame`. Fields used:
  - `SBAchievement.AchievementList[]`: `{ AchievementAlias, ProgressValue, bCompleted, bRecievedReward }`.
  - `DataMap_SBItem` (map) → `.Inventory[]`: `{ ItemAlias, ... }`.
  - `DataMap_SBEnv` (map) → `.ZoneContainerList[]` → `.ZoneEnvStorageList[]`:
    - `EnvStateSlotTag` (current state, FName);
    - `EnvActivate` (`ESBObject_Enable`/`Disable`);
    - `EnvActiveState`;
    - `EnvAlias` (spawn alias);
    - `StateInfoList[]`: `{ StateTagName, bDropedReward, CurrentProgressValue }`;
    - `ActorLocation` (real world position; ignore when state `Off`, because disabled objects
      are parked elsewhere).
  - Also present: `DataMap_SBQuest`, `DataMap_SBActor`, `DataMap_SBEffect`,
    `DataMap_SBAcquisitionSkill`.
- **Serialized property order:** `EnvStateSlotTag` and `EnvActivate` come before `EnvAlias`.
  `StateInfoList` and `ActorLocation` come after the alias, before the following environment
  entry. `savefile.lua` and `tools/debug/savestate.js` associate the location with the preceding
  alias. `tools/debug/savescan.js` reads the state and reward flag.
- Achievement name variants seen: `Ach_Album_Unlock_Item_Records_X`, `_Maintain`, `_Used`,
  `_Popup`; `Acquire_Item_<alias>`; `Records_Passcode_*` quests; `Kill_Character_<alias>` (an entry
  appears only once that character was killed); `PhotoChallenge_<Set>_<n>`.
- **Enemies** (`ZoneNpcStorageList`, per zone container): `EventSpawnId` (IntProperty, the
  `EventSpawnTable.ID`), `SpawnIndex`, `CharacterDataAlias`, `ActorLocation`, `ActorRotation`,
  `LifeState` (IntProperty: 1 alive, 5 dead), `bActiveActor`, `SaveType`. Only spawns of zones you
  have been to are listed; a spawn that is absent was never met. In the Terras Áridas checkpoint:
  373 entries, 366 distinct spawns, 40 dead (all the Eidos 7 drones and bosses), every Terras
  Áridas one alive.
- **Loose items** (`ZoneEventItemStorageList`): `EventSpawnAlias` (spawn point name),
  `ActorLocation`, `ActorRotation`, `SaveType`, `bGetStorage` (true = picked up). Checkpoint: Eidos 7
  mostly true, Terras Áridas 1 of 21.
