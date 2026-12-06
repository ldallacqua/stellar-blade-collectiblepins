# CollectiblePins — Stellar Blade (PC) collectible tracker mod

UE4SS Lua mod that shows **where the collectibles you still don't have are**, inside the game:
outfits, cans, memory sticks, documents, passcodes, gear, exospines, cores, drone and tumbler
modules (including those carried by enemies), photo challenges, supply boxes and chests.

- **Compass bar** on top of the HUD: the nearest uncollected items, with direction and distance.
- **Pins on the game's world map** (menu → Mapa), with the game's own icons, a legend with what is
  left per region, and the item name on hover. They follow drag and zoom.
- Markers **vanish once collected**. The mod reads the game's save file and notices pickups live.
- **F6** shows/hides everything. **F7** logs your position to `out/positions.txt`.

> The mod was called **OutfitPins** until 2026-12-06, when it only showed outfits. To upgrade,
> rename `ue4ss\Mods\OutfitPins` to `ue4ss\Mods\CollectiblePins` (keep its `out\` folder) and change
> the `OutfitPins : 1` line in `mods.txt` (and the entry in `mods.json`, if present).
> Status and next steps: [`docs/HANDOFF.md`](docs/HANDOFF.md).

**PT-BR:** Mod para Stellar Blade no PC. Mostra no próprio jogo onde estão os colecionáveis que você
ainda não pegou: bússola no topo da tela e pins no mapa do jogo. Cada marcador some quando você pega
o item. F6 liga/desliga.

## Install (user)

1. Install UE4SS for Stellar Blade. This project was developed with **UE4SS v3.0.1 Beta #0
   (Git SHA 47477f8)** in `<SteamLibrary>\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\`.
2. Copy `CollectiblePins/` to `...\Win64\ue4ss\Mods\CollectiblePins\`. The mod needs `scripts\` and an empty
   `out\` folder.
3. Add `CollectiblePins : 1` to `...\ue4ss\Mods\mods.txt`.
4. Start the game. The log is `...\ue4ss\UE4SS.log` and the mod's lines start with `[CollectiblePins]`.

## For developers / AI agents

Start with [`AGENTS.md`](AGENTS.md). Everything learned so far is in [`docs/`](docs/):

| Doc | Content |
|---|---|
| [HANDOFF](docs/HANDOFF.md) | Exactly where work stopped, and the next steps |
| [REQUIREMENTS-AND-DECISIONS](docs/REQUIREMENTS-AND-DECISIONS.md) | What the user wants and what was decided |
| [ENGINE-AND-UE4SS-NOTES](docs/ENGINE-AND-UE4SS-NOTES.md) | Rules that keep the game from crashing, plus measured costs |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Mod modules and data flow |
| [GAME-DATA](docs/GAME-DATA.md) | Game tables, save format, achievements, object states |
| [MAP-WIDGET](docs/MAP-WIDGET.md) | In-game map widget internals and the world→map formula |
| [DATA-PIPELINE](docs/DATA-PIPELINE.md) | How the marker database is generated from the game |
| [DEV-WORKFLOW](docs/DEV-WORKFLOW.md) | Deploy, in-game dev channel, screenshots, crash dumps |
| [HISTORY](docs/HISTORY.md) | Bugs and crashes so far, with root causes |

The game's raw data is **not** in this repo. Regenerate it from your own copy of the game: see
DATA-PIPELINE.
