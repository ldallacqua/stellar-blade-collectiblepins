CollectiblePins {VERSION} - collectible tracker for Stellar Blade (PC)
=====================================================================

Shows, inside the game, where the collectibles you still don't have are:
outfits, cans, memory sticks, documents, passcodes, gear, exospines, body/beta/weapon cores,
drone and tumbler modules (including those carried by enemies), photo challenges, supply boxes
and chests.

- A compass bar at the top of the HUD with the nearest items, their direction and distance.
- Pins on the game's own world map (menu > Map), with the game's icons, a legend with what is
  left in the region, and the item name on hover.
- Markers disappear once you collect the item. The mod reads your save file (it never writes
  to it) and notices pickups live.

Language
--------
Portuguese when the game is in Portuguese (Brazil), English otherwise. To force one, create
out\lang.txt containing en or pt.

Keys
----
F6  show / hide the compass and the map pins
F7  write your position to out\positions.txt (useful when reporting a wrong marker)

Requirements
------------
- Stellar Blade on Steam (PC).
- UE4SS for Stellar Blade. Tested with "UE4SS 3.1.0 for StellarBlade":
  https://www.nexusmods.com/stellarblade/mods/148

Install
-------
Extract this archive into
  <Steam library>\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\Mods\
so that you get ...\ue4ss\Mods\CollectiblePins\enabled.txt. Start the game.
If your mods.txt lists "CollectiblePins : 0", change it to 1.

Update: extract over the old folder. Keep out\ (it remembers what you collected).
Disable: delete enabled.txt (or set "CollectiblePins : 0" in mods.txt).
Uninstall: delete the CollectiblePins folder.

Log: ...\Win64\ue4ss\UE4SS.log, lines starting with [CollectiblePins].

Source, issues and verified releases:
  https://github.com/ldallacqua/stellar-blade-collectiblepins
Nexus Mods page:
  https://www.nexusmods.com/stellarblade/mods/4280
