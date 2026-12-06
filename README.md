# CollectiblePins for Stellar Blade (PC)

[![Latest release](https://img.shields.io/github/v/release/ldallacqua/stellar-blade-collectiblepins?label=release)](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/latest)
[![Nexus Mods](https://img.shields.io/badge/Nexus%20Mods-CollectiblePins-d98f40)](https://www.nexusmods.com/stellarblade/mods/4280)
[![CI](https://github.com/ldallacqua/stellar-blade-collectiblepins/actions/workflows/ci.yml/badge.svg)](https://github.com/ldallacqua/stellar-blade-collectiblepins/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A UE4SS Lua mod that shows **where the collectibles you still don't have are**, inside the game:
a compass bar on the HUD and pins on the game's own world map. Each marker disappears once you
pick the item up.

![CollectiblePins](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/download/media/thumbnail.jpg)

## Features

- **Compass bar** at the top of the HUD: the nearest uncollected items, their direction and
  distance, and how many are left in the area.
- **Pins on the world map** (menu → Map), drawn with the game's own icons:
  - a legend with what is left in the region, per category;
  - the item name on hover;
  - they follow drag and zoom.
- **Every collectible**: outfits, cans (NieR cans included), memory sticks, documents, passcodes, gear,
  exospines, body/beta/weapon cores, drone and tumbler modules (including those carried by
  enemies), photo challenges, supply boxes and chests.
- **Markers vanish once collected.** The mod reads your save file (read only: it never writes to
  it) and notices pickups live.
- **English or Portuguese**, following the game's language.
- **Light**: about 0.8% of the game thread while playing, and the map keeps its frame rate while
  zooming ([measurements](docs/PERFORMANCE.md)).

| Compass | Map pins and legend |
|---|---|
| ![Compass](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/download/media/compass-closeup.jpg) | ![Map](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/download/media/map-legend.jpg) |

![Hovering a pin shows the item's name](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/download/media/map-detail.jpg)

## Install

1. Install **UE4SS for Stellar Blade**. Tested with
   [UE4SS 3.1.0 for StellarBlade](https://www.nexusmods.com/stellarblade/mods/148), which installs
   into `...\StellarBlade\SB\Binaries\Win64\ue4ss\`.
2. Download `CollectiblePins-<version>.zip` from
   [Releases](https://github.com/ldallacqua/stellar-blade-collectiblepins/releases/latest) or
   [Nexus Mods](https://www.nexusmods.com/stellarblade/mods/4280).
3. Extract it into `<Steam library>\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\Mods\`.
   You should end up with `...\ue4ss\Mods\CollectiblePins\enabled.txt`.
4. Start the game.

**Update**: extract over the old folder, and keep `out\` (it remembers what you collected).
**Uninstall**: delete `ue4ss\Mods\CollectiblePins\`.

## Use

| Key | What it does |
|---|---|
| **F6** | Shows or hides the compass and the map pins |
| **F7** | Writes your position to `out\positions.txt`, for reporting a wrong marker |

- Language: Portuguese when the game is in Portuguese (Brazil), English otherwise. To force one,
  create `ue4ss\Mods\CollectiblePins\out\lang.txt` containing `en` or `pt`.
- Passcodes show only as "Passcode": the record's title is the code itself.
- "+N unavailable" counts items you cannot get yet, such as rewards of a quest you have not
  started.
- The log is `ue4ss\UE4SS.log`; the mod's lines start with `[CollectiblePins]`.

## Verify your download

Each release is built by [GitHub Actions](.github/workflows/release.yml) from the tagged commit.
The release lists the archive's SHA-256 (also in `SHA256SUMS.txt`), and the archive carries a
signed [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations).

```powershell
Get-FileHash .\CollectiblePins-1.0.0.zip -Algorithm SHA256
gh attestation verify CollectiblePins-1.0.0.zip --repo ldallacqua/stellar-blade-collectiblepins
```

The file on Nexus Mods is the same archive, with the same hash.

## Compatibility and notes

- Steam version on PC. The save file is found from Steam's own files; nothing is sent anywhere.
- Developed with UE4SS 3.1.0 (it logs itself as `v3.0.1 Beta #0, Git SHA 47477f8`). Other UE4SS
  builds are untested.
- Markers come from the game's own tables (positions, items, achievements), read from a copy of
  the game. Items given by events, shops or quest rewards with no place in the world are not
  pinned.
- Found a wrong or missing marker? Stand where it should be, press **F7**, and open an
  [issue](https://github.com/ldallacqua/stellar-blade-collectiblepins/issues) with the last line
  of `out\positions.txt` and what you expected.

## PT-BR

Mod para Stellar Blade no PC. Mostra no próprio jogo onde estão os colecionáveis que você ainda
não pegou: bússola no topo da tela e pins no mapa do jogo, com legenda por categoria e o nome do
item ao passar o mouse. Cada marcador some quando você pega o item. Os textos ficam em português
quando o jogo está em português. **F6** liga/desliga. Instalação: extraia o zip em
`...\SB\Binaries\Win64\ue4ss\Mods\` (precisa do UE4SS).

## Build from source

```powershell
node tools/package.js   # dist\CollectiblePins-<version>.zip, SHA256SUMS.txt, RELEASE_NOTES.md
```

Needs Node 22.2 or later. The archive is reproducible: the same commit gives the same bytes with
the same Node major as the release workflow. Pushing a `v<version>` tag that matches `VERSION` in
`CollectiblePins/scripts/main.lua` publishes a release.

## For developers and AI agents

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
| [PERFORMANCE](docs/PERFORMANCE.md) | How the mod's cost is measured, and the results |
| [DEV-WORKFLOW](docs/DEV-WORKFLOW.md) | Deploy, in-game dev channel, screenshots, crash dumps |
| [HISTORY](docs/HISTORY.md) | Bugs and crashes so far, with root causes |
| [RELEASING](docs/RELEASING.md) | Cutting a release: package, tag, attestation, Nexus Mods upload |

The game's raw data is **not** in this repo. Regenerate it from your own copy of the game: see
DATA-PIPELINE.

## License and credits

[MIT](LICENSE). Stellar Blade is a trademark of its owners; this is an unofficial fan mod, not
affiliated with or endorsed by SHIFT UP or Sony Interactive Entertainment. The thumbnail and the
screenshots are captures from the game. The code was written with AI coding agents, directed,
reviewed and tested in game by the author.
