# Requirements and decisions (from the user)

The user is Brazilian and writes casual Portuguese, mixing in some English. **Always answer them in
Portuguese.**

## Who and why

- Platinumed Stellar Blade on PS5. Now replaying it on PC.
- Does not want to alt-tab to web guides (game8) to find each outfit.
- **Wants to unlock items gradually.** No "buy/unlock everything" mod.

## What they asked for, in order

1. In-game markers showing where outfits/cosmetics are. Markers vanish when collected.
2. "A bússola é mt legal pra lugares que não tem mapa": they like the compass bar for areas with no
   map.
3. "Vamos conseguir por os pins nas localizações?": pins on the game's own map for areas that have
   one. **Done; they loved it.**
4. The floating label/diamond over the box in the 3D world: "mt foda que vc desenha o quadradinho
   exatamente onde o item ta… mas acho que não precisamos. Fica mt na cara. A bússola em cima ja é
   suficiente." **Removed. Do not bring it back** unless asked.
5. **Current:** markers for **all collectibles** the game map does not show:
   - include: cans, memory sticks, documents, passcodes, exteriors (outfits), exospines, gear,
     body/beta/weapon cores, drone/tumbler modules, supply boxes, chests;
   - exclude: camps, waypoints, NPC shops, and anything else the game map already shows.
   See HANDOFF.
6. Question still open: a ~1 s hitch when closing menus. Is it the mod or the game? See HANDOFF §4.

## Constraints and permissions

- **Privacy:** never send the user's e-mail, Steam ID or other personal data to external services.
  Never commit them.
- **Do not publish game assets.** This repo is private, and raw game dumps are git-ignored anyway.
- **Do not download untrusted files** without asking.
- Permissions:
  - The user allowed screen viewing and capture for testing ("pode controlar o pc pra ver a tela").
  - Restarts were approved case by case during debugging. **Ask before killing the game.**
- The user noticed stutter caused by an aggressive background watcher. Keep any polling light.

## Design decisions taken

- UE4SS Lua mod. No pak or asset modding.
- Data comes from the game's own tables and level data, not from web guides. Names are in the game's
  language (PT-BR).
- Collected state:
  - read from the save in memory once per load, in a safe timing window;
  - updated live through hooks on the PlayerController's server-request RPCs;
  - persisted in `out/collected.txt`.
- Compass: top of the HUD, 4 nearest markers, the nearest one labeled with distance, plus a
  header with counts. Unavailable objects are counted as "indisponíveis" and not shown.
- Map pins:
  - diamond plus name to its right;
  - placed in the map's own icon container, so drag and zoom work;
  - pink for outfits.
- New categories get distinct colors close to the web-map legend the user showed. Proposal in
  HANDOFF step 4.
- Labels on the map should not clutter: show them only when zoomed in. This is a proposal; test
  it with the user.
