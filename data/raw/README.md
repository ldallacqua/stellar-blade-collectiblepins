# data/raw (git-ignored)

Raw data dumped from your own copy of Stellar Blade. It is not committed because it is game data.

The mod's dev commands write these files to the mod's `out/` folder in the game directory
(`<SteamLibrary>\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\Mods\CollectiblePins\out\`).
Copy them here with:

```powershell
powershell -ExecutionPolicy Bypass -File tools\sync-raw.ps1
```

Expected files:
- `tbl_<Table>.tsv` and `rows_<Table>.txt` for each table: ZoneEnvSpawnTable, ZoneEnvTable,
  RewardGroupTable, ItemTable, ItemSpawnTable, EventItemTable, CanTable, ShopTable, ShopItemTable,
  ZoneTable, WorldTable, WorldMapTable, ZoneCampTable, IsolatedAreaTable, AlbumTable,
  AchievementTable.
- `harvest_<tag>.tsv`: object positions per world.
- `names.tsv`: cosmetic names.
- `names_collect.tsv`: names for `data/name_keys.tsv`. Pending, see docs/HANDOFF.md.

To regenerate everything from scratch, see `docs/DATA-PIPELINE.md`.
