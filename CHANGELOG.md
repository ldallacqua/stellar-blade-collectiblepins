# Changelog

## 1.0.0 - 2026-12-06

First public release.

- **Compass bar** on top of the HUD: the nearest collectibles you still don't have, with
  direction and distance.
- **Pins on the game's world map**, with the game's own icons, a legend with what is left per
  region, and the item name on hover. They follow drag and zoom.
- Covers outfits, cans, memory sticks, documents, passcodes, gear, exospines, body/beta/weapon
  cores, drone and tumbler modules (including those carried by enemies), photo challenges,
  supply boxes and chests.
- Markers **disappear once collected**: the mod reads the save file (read only) and notices
  pickups live.
- **English and Portuguese**: the texts follow the game's language (Portuguese for pt-BR, English
  otherwise; `out/lang.txt` forces one). Item, record and enemy names are the game's own.
- Light on the game: about 0.8% of the game thread while playing, no fps change on the map.
- **F6** shows or hides everything. **F7** logs your position to `out/positions.txt`.
